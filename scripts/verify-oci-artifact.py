#!/usr/bin/env python3
"""Verify a local OCI image archive produced by `docker buildx build`.

The release workflow uses this script in dry-run mode to prove, before any
artifact is uploaded, that:

  * the archive has a valid OCI layout and every blob matches its digest;
  * every requested platform has an image manifest and config blob;
  * every image manifest is covered by an in-toto SLSA provenance attestation
    and an SPDX/CycloneDX SBOM attestation;
  * every referenced manifest, config and layer blob is present.

Only the Python standard library is used so it runs on a stock GitHub runner.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import tarfile
from pathlib import Path

BLOB_RE = re.compile(r"^blobs/sha256/([0-9a-f]{64})$")
KEEP_BLOB_BYTES = 8 * 1024 * 1024
READ_CHUNK = 1024 * 1024


class VerificationError(Exception):
    pass


def parse_platform(platform: dict | None) -> str | None:
    if not platform:
        return None
    os_name = platform.get("os")
    arch = platform.get("architecture")
    if not os_name or not arch:
        return None
    variant = platform.get("variant")
    value = f"{os_name}/{arch}"
    if variant:
        value = f"{value}/{variant}"
    return value


def platform_matches(found: str, expected: str) -> bool:
    return found == expected or found.startswith(expected + "/")


def verify_archive(archive_path: Path, expected_platforms: list[str], report_path: Path | None, extract_dir: Path | None) -> dict:
    if not archive_path.is_file():
        raise VerificationError(f"OCI archive not found: {archive_path}")
    if not expected_platforms:
        raise VerificationError("At least one expected platform is required")

    files: dict[str, bytes] = {}
    blobs: dict[str, dict] = {}
    try:
        with tarfile.open(archive_path, "r:*") as tar:
            for member in tar.getmembers():
                if not member.isfile():
                    continue
                name = member.name.lstrip("./")
                if name in ("oci-layout", "index.json"):
                    handle = tar.extractfile(member)
                    if handle is None:
                        raise VerificationError(f"Could not read {name}")
                    files[name] = handle.read()
                    continue
                match = BLOB_RE.match(name)
                if not match:
                    # OCI archives from buildx contain only oci-layout, index.json
                    # and blobs/sha256/*.
                    continue
                expected_digest = match.group(1)
                handle = tar.extractfile(member)
                if handle is None:
                    raise VerificationError(f"Could not read blob {name}")
                digest = hashlib.sha256()
                size = 0
                kept: list[bytes] = []
                keep = member.size <= KEEP_BLOB_BYTES
                while True:
                    chunk = handle.read(READ_CHUNK)
                    if not chunk:
                        break
                    digest.update(chunk)
                    size += len(chunk)
                    if keep:
                        kept.append(chunk)
                actual_digest = digest.hexdigest()
                if actual_digest != expected_digest:
                    raise VerificationError(
                        f"Blob digest mismatch for {name}: expected {expected_digest}, got {actual_digest}"
                    )
                blobs[f"sha256:{expected_digest}"] = {
                    "size": size,
                    "data": b"".join(kept) if keep else None,
                }
    except tarfile.TarError as exc:
        raise VerificationError(f"Invalid OCI tar archive: {exc}") from exc

    if "oci-layout" not in files:
        raise VerificationError("Archive is missing oci-layout")
    if "index.json" not in files:
        raise VerificationError("Archive is missing index.json")

    try:
        layout = json.loads(files["oci-layout"])
    except json.JSONDecodeError as exc:
        raise VerificationError(f"Invalid oci-layout JSON: {exc}") from exc
    if "imageLayoutVersion" not in layout:
        raise VerificationError("oci-layout is missing imageLayoutVersion")

    try:
        index = json.loads(files["index.json"])
    except json.JSONDecodeError as exc:
        raise VerificationError(f"Invalid index.json: {exc}") from exc

    def blob_bytes(digest: str) -> bytes:
        if digest not in blobs:
            raise VerificationError(f"Referenced blob is missing from archive: {digest}")
        data = blobs[digest]["data"]
        if data is not None:
            return data
        # Large blobs are not kept in memory; reopen the archive only if a
        # manifest/config/attestation unexpectedly exceeded KEEP_BLOB_BYTES.
        hex_digest = digest.split(":", 1)[1]
        with tarfile.open(archive_path, "r:*") as tar:
            for member in tar.getmembers():
                if member.name.lstrip("./") == f"blobs/sha256/{hex_digest}":
                    handle = tar.extractfile(member)
                    if handle is None:
                        break
                    return handle.read()
        raise VerificationError(f"Could not read referenced blob: {digest}")

    def parse_blob_json(digest: str, label: str) -> dict:
        try:
            return json.loads(blob_bytes(digest))
        except json.JSONDecodeError as exc:
            raise VerificationError(f"Invalid JSON in {label} ({digest}): {exc}") from exc

    image_manifests: list[dict] = []
    attestations: list[dict] = []
    visited: set[str] = set()

    def layer_predicate(layer: dict) -> str | None:
        annotation = (layer.get("annotations") or {}).get("in-toto.io/predicate-type")
        if annotation:
            return annotation
        blob = blob_bytes(layer["digest"])
        try:
            document = json.loads(blob)
        except json.JSONDecodeError:
            return None
        predicate = document.get("predicateType")
        if predicate:
            return predicate
        # Support older in-toto layers where predicateType lives in the
        # statement header.
        return document.get("in-toto.io/predicate-type")

    def walk_descriptor(descriptor: dict, origin: str) -> None:
        digest = descriptor.get("digest")
        if not digest:
            raise VerificationError(f"Descriptor without digest in {origin}")
        if digest not in blobs:
            raise VerificationError(f"Descriptor {digest} in {origin} has no blob")
        if digest in visited:
            return
        visited.add(digest)
        document = parse_blob_json(digest, f"descriptor {origin}")
        annotations = descriptor.get("annotations") or {}
        platform = parse_platform(descriptor.get("platform"))

        if "manifests" in document:
            for child_index, child in enumerate(document["manifests"]):
                walk_descriptor(child, f"{origin}.manifests[{child_index}]")
            return

        if "config" in document and "layers" in document:
            config_digest = (document.get("config") or {}).get("digest")
            if not config_digest:
                raise VerificationError(f"Manifest {digest} has no config digest")
            if config_digest not in blobs:
                raise VerificationError(f"Manifest {digest} references missing config {config_digest}")
            config = parse_blob_json(config_digest, f"image config {config_digest}")
            for layer_index, layer in enumerate(document.get("layers") or []):
                layer_digest = layer.get("digest")
                if not layer_digest or layer_digest not in blobs:
                    raise VerificationError(
                        f"Manifest {digest} references missing layer {layer_digest} (index {layer_index})"
                    )

            reference_type = annotations.get("vnd.docker.reference.type")
            if reference_type == "attestation-manifest":
                subject = annotations.get("vnd.docker.reference.digest")
                for layer_index, layer in enumerate(document.get("layers") or []):
                    predicate = layer_predicate(layer)
                    if not predicate:
                        raise VerificationError(
                            f"Attestation manifest {digest} layer {layer_index} has no predicate type"
                        )
                    attestations.append(
                        {
                            "subject": subject,
                            "predicate_type": predicate,
                            "manifest": digest,
                            "layer": layer["digest"],
                        }
                    )
            else:
                image_manifests.append(
                    {
                        "digest": digest,
                        "platform": platform,
                        "config": config_digest,
                        "layers": len(document.get("layers") or []),
                        "architecture": (config.get("architecture") if isinstance(config, dict) else None),
                        "os": (config.get("os") if isinstance(config, dict) else None),
                    }
                )
            return

        # Unknown document types are tolerated only if not an expected image.
        if annotations.get("vnd.docker.reference.type") == "attestation-manifest":
            raise VerificationError(f"Malformed attestation manifest: {digest}")

    for manifest_index, descriptor in enumerate(index.get("manifests") or []):
        walk_descriptor(descriptor, f"index.manifests[{manifest_index}]")

    manifest_by_platform: dict[str, list[dict]] = {}
    for manifest in image_manifests:
        platform = manifest["platform"]
        if not platform:
            config_platform = parse_platform({"os": manifest.get("os"), "architecture": manifest.get("architecture")})
            platform = config_platform
        if not platform:
            continue
        manifest_by_platform.setdefault(platform, []).append(manifest)

    matched_platforms: dict[str, dict] = {}
    for expected in expected_platforms:
        matches = [
            (found, entries)
            for found, entries in manifest_by_platform.items()
            if platform_matches(found, expected)
        ]
        if not matches:
            available = sorted(manifest_by_platform)
            raise VerificationError(
                f"Expected platform {expected} not found in OCI archive (found: {', '.join(available) or 'none'})"
            )
        matched_platforms[expected] = {
            "descriptor_platform": matches[0][0],
            "digests": [entry["digest"] for entry in matches[0][1]],
            "manifests": matches[0][1],
        }

    def is_provenance(predicate: str) -> bool:
        return predicate.startswith("https://slsa.dev/provenance/")

    def is_sbom(predicate: str) -> bool:
        lowered = predicate.lower()
        return "spdx.dev/" in lowered or "cyclonedx.org/" in lowered

    extracted: list[dict] = []
    for expected, info in matched_platforms.items():
        for manifest_digest in info["digests"]:
            subject_attestations = [a for a in attestations if a["subject"] == manifest_digest]
            predicates = [a["predicate_type"] for a in subject_attestations]
            if not any(is_provenance(p) for p in predicates):
                raise VerificationError(
                    f"No SLSA provenance attestation found for {expected} manifest {manifest_digest} "
                    f"(attestations: {predicates or 'none'})"
                )
            if not any(is_sbom(p) for p in predicates):
                raise VerificationError(
                    f"No SBOM attestation found for {expected} manifest {manifest_digest} "
                    f"(attestations: {predicates or 'none'})"
                )
            info.setdefault("attestations", []).extend(subject_attestations)
            extracted.extend(subject_attestations)

    if not attestations:
        raise VerificationError("No attestation manifests found in OCI archive")

    total_blob_bytes = sum(blob["size"] for blob in blobs.values())
    report = {
        "archive": str(archive_path),
        "oci_layout_version": layout.get("imageLayoutVersion"),
        "expected_platforms": expected_platforms,
        "platforms": {
            expected: {
                "descriptor_platform": info["descriptor_platform"],
                "image_manifests": info["digests"],
                "attestations": [
                    {
                        "subject": a["subject"],
                        "predicate_type": a["predicate_type"],
                        "layer": a["layer"],
                    }
                    for a in info.get("attestations", [])
                ],
            }
            for expected, info in matched_platforms.items()
        },
        "blob_count": len(blobs),
        "blob_bytes": total_blob_bytes,
        "image_manifest_count": len(image_manifests),
        "attestation_count": len(attestations),
        "verified": True,
    }

    if extract_dir:
        extract_dir.mkdir(parents=True, exist_ok=True)
        seen_layers: set[str] = set()
        for entry in extracted:
            if entry["layer"] in seen_layers:
                continue
            seen_layers.add(entry["layer"])
            kind = "provenance" if is_provenance(entry["predicate_type"]) else "sbom" if is_sbom(entry["predicate_type"]) else "attestation"
            platform = next(
                (exp for exp, info in matched_platforms.items() if entry["subject"] in info["digests"]),
                "unknown",
            )
            filename = f"{kind}-{platform.replace('/', '_')}-{entry['layer'].split(':', 1)[1][:12]}.json"
            (extract_dir / filename).write_bytes(blob_bytes(entry["layer"]))
        report["extracted_attestations"] = sorted(p.name for p in extract_dir.iterdir() if p.is_file())

    if report_path:
        report_path.parent.mkdir(parents=True, exist_ok=True)
        report_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

    return report


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path, help="Path to the OCI archive tar")
    parser.add_argument(
        "--platforms",
        required=True,
        help="Comma-separated expected platforms, e.g. linux/amd64,linux/arm64",
    )
    parser.add_argument("--report", type=Path, help="Write a JSON verification report")
    parser.add_argument("--extract-dir", type=Path, help="Extract SBOM/provenance attestation JSON files")
    args = parser.parse_args()

    platforms = [item.strip() for item in args.platforms.split(",") if item.strip()]
    try:
        report = verify_archive(args.archive, platforms, args.report, args.extract_dir)
    except VerificationError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print(
        "Verified OCI archive: "
        f"{report['archive']} ({report['blob_count']} blobs, {report['blob_bytes']} bytes, "
        f"{report['image_manifest_count']} image manifests, {report['attestation_count']} attestations)"
    )
    for expected, info in report["platforms"].items():
        predicates = sorted({a["predicate_type"] for a in info["attestations"]})
        print(f"  - {expected}: {info['image_manifests'][0]} ({len(info['image_manifests'])} manifest(s))")
        for predicate in predicates:
            print(f"      attestation: {predicate}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
