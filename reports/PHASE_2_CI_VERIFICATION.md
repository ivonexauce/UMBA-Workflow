# Phase 2 CI Verification — UMBA Workflow

**Date:** 2026-12-30  
**Repository:** `ivonexauce/UMBA-Workflow`  
**Workflow:** `Docker Hub Release` (workflow id `471727129`)  
**Final dry-run run:** [`52704905087`](https://github.com/ivonexauce/UMBA-Workflow/actions/runs/52704905087)  
**Trigger:** `workflow_dispatch`  
**Ref/commit:** `feature/umba-workflow-rebrand` @ `a35125719544ddfe43aea83d26b5033e7b28885b`  
**Inputs:** `tag=v0.1.0`, `publish=false`, `platforms=linux/amd64,linux/arm64`  
**Duration:** 2026-12-30T07:40:17Z → 2026-12-30T07:50:22Z (~10 min)  
**Result:** **success** (all four jobs succeeded)

## 1. Summary

The release workflow executed end-to-end in dry-run mode and succeeded. It
validated inputs, ran the web tests/build, built and blockingly scanned the
Linux/AMD64 image with **0** fixable `HIGH`/`CRITICAL` findings, built a
multi-arch OCI archive (`linux/amd64` + `linux/arm64`) with SBOM and SLSA
provenance attestations, verified platforms/blob digests/attestations/SHA-256
checksum on the runner, and uploaded dry-run verification artifacts.

**Nothing was published:** the Docker Hub login step and the multi-arch
build/push publish step were both skipped; `publish=false`; no tags were
created; Docker Hub reports
`{"count":0,"next":null,"previous":null,"results":[]}` for
`ivonexauceumba/umba-workflow` tags. No Docker Hub credentials were requested
or exposed.

## 2. Job results

| Job | Started → Completed (UTC) | Result | Key outcome |
|-----|---------------------------|--------|-------------|
| Validate release inputs | 07:40:26 → 07:40:31 | success | Tag format `v0.1.0`, platforms `linux/amd64,linux/arm64`, dry-run `publish=false`, checkout ref `refs/heads/feature/umba-workflow-rebrand`; tag-existence check skipped for dry-run (only required for publish) |
| Test and build web bundle | 07:40:45 → 07:41:12 | success | Bun 1.5.0, embed SDK fetch, frozen dependencies, Tailwind class check, 4 test files / **37 tests passed**, production web build completed (`built in 2.44s`) |
| Build and scan image | 07:40:37 → 07:42:07 | success | Built `linux/amd64` image; blocking Trivy 0.70.0 scan (`--severity HIGH,CRITICAL --ignore-unfixed --exit-code 1`) exited 0 with **0 results**; uploaded SARIF `trivy-sarif-v0.1.0` (artifact zip 552 bytes; 850-byte SARIF with 0 rules/results) |
| Build multi-arch artifacts (dry run or publish) | 07:42:15 → 07:50:21 | success | Docker Hub login skipped; built `linux/amd64,linux/arm64` OCI archive; verifier passed; publish/push step skipped; uploaded `dryrun-verification-v0.1.0` and build records; summary written |

## 3. Multi-arch OCI and attestation verification

The dry-run multi-arch job used QEMU/Buildx, produced
`dist/umba-workflow-oci.tar`, and verified it with
`scripts/verify-oci-artifact.py` before upload:

```
Verified OCI archive: dist/umba-workflow-oci.tar (77 blobs, 1168121337 bytes, 2 image manifests, 4 attestations)
  - linux/amd64: sha256:67bedf7b61616a0ab7f5afcf6a0c232152ed49c81b7a67087ad44d7212e0db0b (1 manifest(s))
      attestation: https://slsa.dev/provenance/v1
      attestation: https://spdx.dev/Document
  - linux/arm64: sha256:a1033556be4910354454a6e8ab5ebb0356cd2695db54d202f271a4c77bb680d1 (1 manifest(s))
      attestation: https://slsa.dev/provenance/v1
      attestation: https://spdx.dev/Document
Verified dry-run OCI archive checksum: 009975474f83143e0b1efde8cce95e4182d6f817d4f2d7ae446980bdee7e0b39  dist/umba-workflow-oci.tar
```

Verification report (`oci-verification.json` from artifact
`dryrun-verification-v0.1.0`, artifact ID `18221842734`):

- `oci_layout_version`: `1.0.0`; `verified`: true.
- Expected platforms: `linux/amd64`, `linux/arm64`; both present with one
  image manifest each.
- Per platform, two attestations: SPDX SBOM (`https://spdx.dev/Document`,
  SPDX-2.3, Syft 1.57.2 / BuildKit 0.35.2) and SLSA provenance v1
  (`https://slsa.dev/provenance/v1`); 4 attestations total.
- Provenance records image revision
  `a35125719544ddfe43aea83d26b5033e7b28885b` and base
  `ghcr.io/activepieces/activepieces@0.95.0` per platform.
- `sha256sum -c` passed on the runner; checksum artifact content:
  `009975474f83143e0b1efde8cce95e4182d6f817d4f2d7ae446980bdee7e0b39  dist/umba-workflow-oci.tar`.

Artifacts uploaded by the run:

| Artifact | ID | Size | Contents |
|----------|----|------|----------|
| `dryrun-verification-v0.1.0` | 18221842734 | 2,359,571 bytes | `oci-verification.json`, `umba-workflow-oci.tar.sha256`, extracted SBOM/provenance attestations for both platforms |
| `trivy-sarif-v0.1.0` | 18220379760 | 552 bytes | `trivy-results.sarif` (0 results) |
| Action build records | 18222506665, 18222255210 | 198,095 / 59,735 bytes | `docker/build-push-action` `.dockerbuild` metadata (not OCI images; the OCI archive itself was intentionally not uploaded to avoid publishing/uploading ~1.17 GB) |

Artifact zip SHA-256 digests recorded in the job logs:
`dryrun-verification-v0.1.0` `64c45dbc327564560655162f8c08849538a3937c2c7ac7a11924d4990e81f6c4`;
`trivy-sarif-v0.1.0` `9f3d78edd890b64219e64fe6efc0c55cb3e0d3c4276a4ece4669de475dc9ab19`.

## 4. Safety gates confirmed

- **Dry-run ref constraint:** `ref` input is only allowed when `publish=false`;
  the final run used the branch ref without a tag.
- **No Docker Hub login on dry-run:** step 5 `Log in to Docker Hub` =
  `skipped`.
- **No push on dry-run:** step 9 `Build and push multi-arch image (publish)` =
  `skipped`; only the OCI archive was exported to the runner workspace and the
  verification artifacts were uploaded to GitHub Actions.
- **Tag/commit verification:** step 4 `Verify release tag exists and matches
  checked-out commit` was `skipped` only because this was a dry-run on a
  branch. The script remains enforced for publish runs.
- **Publish remains fail-closed:** publishing requires `publish=true`,
  existing matching tag, green validate/test/build-scan, and repository
  secrets; the publish path was not exercised or approved.
- **Blocking scan:** the Trivy step uses `--exit-code 1` and fails the job on
  any fixable `HIGH`/`CRITICAL`; the job succeeded with 0 results.

## 5. Pre-CI local validation

- Workflow YAML parsed successfully; every extracted `run` block passed
  `bash -n`.
- `actionlint` 1.7.7 passed with exit 0.
- `scripts/verify-oci-artifact.py` tested locally:
  - positive fixture with 2 platforms and 4 attestations passed; report showed
    both platforms/manifests/attestations;
  - negative tests with a corrupt blob digest, missing platform, and missing
    attestations each failed as intended.

## 6. History and limitations

- An earlier dry-run (`52464325425`, 2026-12-29) was **cancelled** after the
  multi-arch job spent ~1 hour building the ARM64 web bundle under QEMU
  emulation. Commit `a351257` pinned the static web-build stage to
  `$BUILDPLATFORM`; the final run completed multi-arch build + verification in
  ~8 minutes for that job.
- Dry-run does **not** test Docker Hub authentication or pushing, tag-based
  publish triggers, registry immutability, or pull-back of published images.
  A controlled publish rehearsal is still required before publication.
- The workflow uploads build records and verification artifacts, not the OCI
  image archive; the checksum identifies the archive built on the runner.
- GitHub Actions emitted Node.js 20 deprecation warnings for pinned action
  majors (`actions/checkout@v4`, `actions/upload-artifact@v4`,
  `docker/build-push-action@v6`, etc.); they are warnings only and did not
  affect the run. Upgrading actions should be reviewed separately.
- Public release remains **NOT APPROVED** pending sandbox implementation,
  AMD64 runtime validation, publish-path rehearsal, a human/independent
  security review, and a new independent pre-release audit.

## 7. Evidence location

CI metadata, downloaded verification artifacts, SARIF, and job logs were saved
for this session under `/tmp/phase2-evidence/ci/` (run JSON, artifacts,
`oci-verification.json`, attestations, SARIF, and sanitized logs). These
temporary files are not committed to the repository; the run is permanently
available at the GitHub Actions URL above and the verification report content
is reproduced in Section 3.
