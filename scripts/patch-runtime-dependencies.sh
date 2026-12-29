#!/usr/bin/env bash
# Patch vulnerable runtime dependencies in the pinned upstream Activepieces
# 0.95.0 image. Run as root during the image build, before switching to the
# non-root `node` user.
#
# Three mechanisms are used:
#   1. Replace packages that have no fixed copy in the upstream image with
#      exact, integrity-verified npm tarballs (in place, keeping Bun's
#      isolated-store symlinks intact).
#   2. Re-point Bun isolated-store symlinks from vulnerable copies to fixed
#      copies that already ship in the upstream image, then delete the old
#      vulnerable store entries.
#   3. Patch the pinned global npm 12.2.3 to use tar 8.2.3 (npm still bundles
#      tar 7.x, which has no fixed 7.x release). The upstream files are
#      hash-verified before patching and hash-verified afterwards; a local
#      npm pack/install/publish/diff smoke test runs before the build ends.
#
# All tarball URLs, versions, file hashes and SHA-512 integrity values are
# pinned here so the patch is reproducible and auditable. No package lifecycle
# scripts are executed.
set -euo pipefail

APP_ROOT="${APP_ROOT:-/usr/src/app}"
NPM_ROOT="${NPM_ROOT:-/usr/local/lib/node_modules/npm}"
BUN_STORE="$APP_ROOT/node_modules/.bun"
WORK_DIR="$(mktemp -d /tmp/umba-runtime-deps.XXXXXX)"
trap 'rm -rf "$WORK_DIR"' EXIT

command -v node >/dev/null
command -v curl >/dev/null
command -v tar >/dev/null
command -v npm >/dev/null
[ -d "$BUN_STORE" ] || { echo "ERROR: Bun store not found at $BUN_STORE" >&2; exit 1; }
[ -d "$NPM_ROOT" ] || { echo "ERROR: npm not found at $NPM_ROOT" >&2; exit 1; }

TAR_VERSION="8.2.3"
TAR_URL="https://registry.npmjs.org/tar/-/tar-${TAR_VERSION}.tgz"
TAR_INTEGRITY="sha512-we+Kl9CewW7UKfWyucbG0RaTM19pAroyV7nb1+/nW39rv04rj3Re08IAdsSACxGDbQLWbwTDuToWT0nWVJHBeQ=="

verify_integrity() {
  node - "$1" "$2" <<'NODE'
const crypto = require('node:crypto');
const fs = require('node:fs');
const [file, rawExpected] = process.argv.slice(2);
const expected = rawExpected.replace(/^sha512-/, '');
const actual = crypto.createHash('sha512').update(fs.readFileSync(file)).digest('base64');
if (actual !== expected) {
  console.error(`SHA-512 mismatch for ${file}`);
  console.error(`  expected ${expected}`);
  console.error(`  actual   ${actual}`);
  process.exit(1);
}
NODE
}

download_verified_tarball() {
  local url="$1" integrity="$2" tgz="$3" extract="$4" label="$5"
  curl -fsSL --retry 5 --retry-delay 2 "$url" -o "$tgz"
  verify_integrity "$tgz" "$integrity"
  rm -rf "$extract"; mkdir -p "$extract"
  tar -xzf "$tgz" -C "$extract"
  [ -d "$extract/package" ] || { echo "ERROR: invalid npm tarball for ${label}" >&2; exit 1; }
}

replace_package() {
  local label="$1" url="$2" integrity="$3" dest="$4"
  local safe="${label//[^a-zA-Z0-9_.-]/_}"
  local tgz="$WORK_DIR/${safe}.tgz"
  local extract="$WORK_DIR/${safe}"
  echo "Replacing ${label} at ${dest#/usr/src/app/}"
  [ -d "$dest" ] || { echo "ERROR: missing destination ${dest}" >&2; exit 1; }
  download_verified_tarball "$url" "$integrity" "$tgz" "$extract" "$label"
  rm -rf "$dest"
  mkdir -p "$dest"
  cp -a "$extract/package/." "$dest/"
}

replace_in_store() {
  local pattern="$1" inner="$2" label="$3" url="$4" integrity="$5"
  local matches=0 base dest
  shopt -s nullglob
  for base in "$BUN_STORE"/$pattern; do
    [ -d "$base" ] || continue
    dest="$base/node_modules/$inner"
    replace_package "$label" "$url" "$integrity" "$dest"
    matches=$((matches + 1))
  done
  shopt -u nullglob
  if [ "$matches" -eq 0 ]; then
    echo "ERROR: no Bun store entries matched ${pattern}" >&2
    exit 1
  fi
}

# ---------------------------------------------------------------------------
# 1. Replace vulnerable packages with fixed, integrity-verified releases.
# ---------------------------------------------------------------------------
replace_in_store 'simple-git@3.36.0*' 'simple-git' 'simple-git@4.3.0' \
  'https://registry.npmjs.org/simple-git/-/simple-git-4.3.0.tgz' \
  'sha512-/S0m9P14NxrmRWcf47f+17fX7DQpFiQDjR5OMUfOiKqy/W2FSBmioKSxJAfx1rmSXt6fxF9a1M/CKgqVnSC7ag=='

replace_in_store '@simple-git+argv-parser@1.1.1' '@simple-git/argv-parser' '@simple-git/argv-parser@3.1.3' \
  'https://registry.npmjs.org/@simple-git/argv-parser/-/argv-parser-3.1.3.tgz' \
  'sha512-k1vjCmF04QXDnnLY3UXvck1TGzaPL1Ky9WSsX+2hh5YRKW7mmYjUMy1bItZTcfC5TJDx1TScIhRNk2HAOCyPPw=='

replace_in_store 'axios@1.20.0*' 'axios' 'axios@1.21.0' \
  'https://registry.npmjs.org/axios/-/axios-1.21.0.tgz' \
  'sha512-YCzXMB53Q9PZBsh7yN7wtapit4WepwcHS2fP8QhGsBxSz5YtgYobV7GGlWlAJi+RxfU77GQTQi2DSLUma42EYA=='

replace_in_store 'mammoth@1.11.0' 'mammoth' 'mammoth@1.12.3' \
  'https://registry.npmjs.org/mammoth/-/mammoth-1.12.3.tgz' \
  'sha512-kkv2MrSFk3f/w3uLsz4FG/91LdWp2j+qmp7AjG2v7w2xgX5YDxiaFlaWourXrXtyUR6335+9guyIlPBnhHLvKw=='

replace_in_store 'tar@6.2.1' 'tar' 'tar@8.2.3 (replaces 6.2.1)' \
  "$TAR_URL" "$TAR_INTEGRITY"

replace_in_store 'tar@7.5.24' 'tar' 'tar@8.2.3 (replaces 7.5.24)' \
  "$TAR_URL" "$TAR_INTEGRITY"

# ---------------------------------------------------------------------------
# 2. Patch pinned npm 12.2.3 to work with tar 8.2.3.
# ---------------------------------------------------------------------------
echo "Patching npm tar 7.x call sites for tar ${TAR_VERSION}"
node - "$NPM_ROOT" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const root = process.argv[2];
const pkgPath = path.join(root, 'package.json');
const pkg = JSON.parse(fs.readFileSync(pkgPath, 'utf8'));
if (pkg.version !== '12.2.3') {
  throw new Error(`Expected npm 12.2.3 at ${root}, found ${pkg.version}`);
}
NODE

NPM_TAR_TGZ="$WORK_DIR/npm-tar-${TAR_VERSION}.tgz"
NPM_TAR_EXTRACT="$WORK_DIR/npm-tar-${TAR_VERSION}"
download_verified_tarball "$TAR_URL" "$TAR_INTEGRITY" "$NPM_TAR_TGZ" "$NPM_TAR_EXTRACT" "npm tar@${TAR_VERSION}"
rm -rf "$NPM_ROOT/node_modules/tar"
mkdir -p "$NPM_ROOT/node_modules/tar"
cp -a "$NPM_TAR_EXTRACT/package/." "$NPM_ROOT/node_modules/tar/"

node - "$NPM_ROOT" "$BUN_STORE" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const [npmRoot, bunStore] = process.argv.slice(2);
const sha256 = data => crypto.createHash('sha256').update(data).digest('hex');

// Resolve node-gyp 8.4.1 inside Bun's store (the suffix may vary by platform).
const nodeGypEntries = fs.readdirSync(bunStore).filter(name => name.startsWith('node-gyp@8.4.1'));
if (nodeGypEntries.length !== 1) {
  throw new Error(`Expected one node-gyp@8.4.1 store entry, found: ${nodeGypEntries.join(', ')}`);
}
const nodeGypInstall = path.join(
  bunStore, nodeGypEntries[0], 'node_modules', 'node-gyp', 'lib', 'install.js'
);

const files = [
  {
    path: path.join(npmRoot, 'lib/utils/tar.js'),
    sha256: '4e2b3f4dd2d35e3eb31fe27c91ca89798e832aa813db946c8773fffab50ceae6',
    result: '0a6bd95caf7a03458b5910a9e7221aec10848c06e1b6d8f5505592c538f3574c',
    edits: [[`  // reads contents of tarball
  const stream = tar.t({
    onentry (entry) {
      totalEntries++
      totalEntrySize += entry.size
      const p = entry.path
      if (p.startsWith('package/node_modules/') && p !== 'package/node_modules/') {
        const name = p.match(/^package\\/node_modules\\/((?:@[^/]+\\/)?[^/]+)/)[1]
        bundled.add(name)
      }
      files.push({
        path: entry.path.replace(/^package\\//, ''),
        size: entry.size,
        mode: entry.mode,
      })
    },
  })
  stream.end(tarball)`,
`  // reads contents of tarball (tar 8: async list over buffer input)
  await tar.t({
    input: tarball,
    onEntry (entry) {
      totalEntries++
      totalEntrySize += entry.size
      const p = entry.path
      if (p.startsWith('package/node_modules/') && p !== 'package/node_modules/') {
        const name = p.match(/^package\\/node_modules\\/((?:@[^/]+\\/)?[^/]+)/)[1]
        bundled.add(name)
      }
      files.push({
        path: entry.path.replace(/^package\\//, ''),
        size: entry.size,
        mode: entry.mode,
      })
    },
  })`]],
  },
  {
    path: path.join(npmRoot, 'lib/commands/stage/download.js'),
    sha256: '2db24308b3221cb1a0260c654961727c648c4490d8910c0c10c1f4c24e0546c5',
    result: 'f48001358fdc6bbb945294aba46ca461b666f15c736177315996e38af789992a',
    edits: [[`    const stream = tar.t({
      onentry (entry) {
        if (entry.path === 'package/package.json') {
          const chunks = []
          entry.on('data', c => chunks.push(c))
          entry.on('end', () => {
            manifestJson = JSON.parse(Buffer.concat(chunks).toString())
          })
        } else {
          entry.resume()
        }
      },
    })
    // node-tar uses Minipass which processes synchronously on .end()
    stream.end(tarballData)`,
`    await tar.t({
      input: tarballData,
      onEntry: async (entry) => {
        if (entry.path === 'package/package.json') {
          manifestJson = JSON.parse(await entry.text())
        }
      },
    })`]],
  },
  {
    path: path.join(npmRoot, 'node_modules/pacote/lib/dir.js'),
    sha256: '8ac1c50bdb3a74d6c3e3730185b681fe3f474b3e907cc0614b905338c3b55339',
    result: '68576efbe10a70a9f27d3f39513ba2eeeffd78f8d65e6fb9338aef9bd983ad2e',
    edits: [
      [`const { tmpdir } = require('node:os')
const packlist = require('npm-packlist')`,
`const { tmpdir } = require('node:os')
const { Readable } = require('node:stream')
const packlist = require('npm-packlist')`],
      [`        const source = tar.c(options, files)
        // the strip temp file must outlive content consumption, so clean up once the stream is done`,
`        // tar 8 returns a web ReadableStream; wrap it in a Node.js Readable for Minipass piping.
        const source = Readable.fromWeb(tar.c(options, files))
        // the strip temp file must outlive content consumption, so clean up once the stream is done`],
    ],
  },
  {
    path: path.join(npmRoot, 'node_modules/pacote/lib/fetcher.js'),
    sha256: 'b7d5a642322323017f778d113729a87dd340d4155bab90c44089b8b0ffced486',
    result: 'f29cf4db3609e4ce366031b6f4c3217134758a278ea016472c24f1e16b50ed3e',
    edits: [[`  #extract (dest, tarball) {
    const extractor = tar.x(this.#tarxOptions({ cwd: dest }))
    const p = new Promise((resolve, reject) => {
      extractor.on('end', () => {
        resolve({
          resolved: this.resolved,
          integrity: this.integrity && String(this.integrity),
          from: this.from,
        })
      })

      extractor.on('error', er => {
        log.warn('tar', er.message)
        log.silly('tar', er)
        reject(er)
      })

      tarball.on('error', er => reject(er))
    })

    tarball.pipe(extractor)
    return p
  }`,
`  #extract (dest, tarball) {
    const { PassThrough } = require('node:stream')
    const input = new PassThrough()
    tarball.on('error', er => input.destroy(er))
    const p = tar.x({ ...this.#tarxOptions({ cwd: dest }), input })
      .then(() => ({
        resolved: this.resolved,
        integrity: this.integrity && String(this.integrity),
        from: this.from,
      }))
      .catch(er => {
        input.destroy()
        log.warn('tar', er.message)
        log.silly('tar', er)
        throw er
      })
    tarball.pipe(input)
    return p
  }`]],
  },
  {
    path: path.join(npmRoot, 'node_modules/libnpmdiff/lib/tarball.js'),
    sha256: 'fb5db8efd2c8c708ab556ceeaa808083032b6ef6a4f86e843c9aef3e55e0a2a7',
    result: 'acb1b5a349cc5f46e2e5cfd1cec4c91cee972e333e3c4d618d1dc7eb36b74b93',
    edits: [[`    .then(files =>
      tar.c(tarCreateOptions(manifest), files).concat()
    )`,
`    .then(async files =>
      Buffer.from(await new Response(tar.c(tarCreateOptions(manifest), files)).arrayBuffer())
    )`]],
  },
  {
    path: path.join(npmRoot, 'node_modules/libnpmdiff/lib/untar.js'),
    sha256: '945beeab5e36f3f0097570fb52767e51b1dd0fb5b214c32ac3028f71ea37a9f2',
    result: '453d7d034c2b518a21b1d1d5b7319ae9f57b2b5f1ff8387bac3ce296d87d3782',
    edits: [
      [`  tar.list({
    filter: (path, entry) => {
      const fileMatch = () =>`,
`  tar.listSync({
    input: item,
    onEntry: (entry) => {
      const path = entry.path
      const fileMatch = () =>`],
      [`          content = entry.concat()`,
`          content = Buffer.from(entry.bytes())`],
      [`        return true
      }
    },
  })
    .on('error', /* istanbul ignore next */ e => {
      throw e
    })
    .end(item)`,
`      }
    },
  })`],
    ],
  },
  {
    path: path.join(npmRoot, 'node_modules/node-gyp/lib/install.js'),
    sha256: 'f0a0017fec48692a8eb8922b6eaff8d12f4a4eb1af4e42f23efa3e8797dff2c3',
    result: 'fd2c76f8ad8f91b6756a2ffbdcd0132460617bfb9f43e19d3ada14427af1d5ca',
    edits: [
      [`const { Transform, promises: { pipeline } } = require('stream')`,
`const { Transform, PassThrough, promises: { pipeline } } = require('stream')`],
      [`            await pipeline(
              res.body,
              // content checksum
              new ShaSum((_, checksum) => {
                const filename = path.basename(release.tarballUrl).trim()
                contentShasums[filename] = checksum
                log.verbose('content checksum', filename, checksum)
              }),
              tar.extract({
                strip: 1,
                cwd: tarExtractDir,
                filter: isValid,
                onwarn
              })
            )`,
`            const tarInput = new PassThrough()
            const extractPromise = tar.extract({
              input: tarInput,
              strip: 1,
              cwd: tarExtractDir,
              filter: isValid,
              onwarn
            })
            extractPromise.catch(er => tarInput.destroy(er))
            await Promise.all([
              pipeline(
                res.body,
                // content checksum
                new ShaSum((_, checksum) => {
                  const filename = path.basename(release.tarballUrl).trim()
                  contentShasums[filename] = checksum
                  log.verbose('content checksum', filename, checksum)
                }),
                tarInput
              ),
              extractPromise
            ])`],
    ],
  },
  {
    path: nodeGypInstall,
    sha256: 'ddd4983c08feb8611054fff016f128f2871974ba4311570ccff30b585d5bd523',
    result: 'c3d8265f589bfbba75b03e73e338961378e4e319a34b3c359ecdafcffad1718c',
    edits: [[`        await streamPipeline(
          res.body,
          // content checksum
          new ShaSum((_, checksum) => {
            const filename = path.basename(release.tarballUrl).trim()
            contentShasums[filename] = checksum
            log.verbose('content checksum', filename, checksum)
          }),
          tar.extract({
            strip: 1,
            cwd: devDir,
            filter: isValid
          })
        )`,
`        const tarInput = new stream.PassThrough()
        const extractPromise = tar.extract({
          input: tarInput,
          strip: 1,
          cwd: devDir,
          filter: isValid
        })
        extractPromise.catch(er => tarInput.destroy(er))
        await Promise.all([
          streamPipeline(
            res.body,
            // content checksum
            new ShaSum((_, checksum) => {
              const filename = path.basename(release.tarballUrl).trim()
              contentShasums[filename] = checksum
              log.verbose('content checksum', filename, checksum)
            }),
            tarInput
          ),
          extractPromise
        ])`]],
  },
];

for (const file of files) {
  let text = fs.readFileSync(file.path, 'utf8');
  const originalHash = sha256(text);
  if (originalHash !== file.sha256) {
    throw new Error(`Unexpected original content for ${file.path}: ${originalHash}`);
  }
  for (const [index, [oldText, newText]] of file.edits.entries()) {
    const occurrences = text.split(oldText).length - 1;
    if (occurrences !== 1) {
      throw new Error(`${file.path}: edit ${index} matched ${occurrences} times, expected 1`);
    }
    text = text.replace(oldText, newText);
  }
  const resultHash = sha256(text);
  if (resultHash !== file.result) {
    throw new Error(`Patched content hash mismatch for ${file.path}: ${resultHash}`);
  }
  fs.writeFileSync(file.path, text);
  console.log(`Patched ${file.path}`);
}
NODE

for f in \
  "$NPM_ROOT/lib/utils/tar.js" \
  "$NPM_ROOT/lib/commands/stage/download.js" \
  "$NPM_ROOT/node_modules/pacote/lib/dir.js" \
  "$NPM_ROOT/node_modules/pacote/lib/fetcher.js" \
  "$NPM_ROOT/node_modules/libnpmdiff/lib/tarball.js" \
  "$NPM_ROOT/node_modules/libnpmdiff/lib/untar.js" \
  "$NPM_ROOT/node_modules/node-gyp/lib/install.js"; do
  node --check "$f"
done

echo "Running npm smoke tests against patched npm + tar ${TAR_VERSION}"
[ "$(npm --version)" = "12.2.3" ] || { echo "ERROR: npm version changed" >&2; exit 1; }
SMOKE_DIR="$WORK_DIR/npm-smoke"
mkdir -p "$SMOKE_DIR/home" "$SMOKE_DIR/pkg" "$SMOKE_DIR/install-dir" "$SMOKE_DIR/install-tgz"
cat > "$SMOKE_DIR/pkg/package.json" <<'JSON'
{"name":"umba-npm-smoke","version":"1.0.0","main":"index.js"}
JSON
echo 'module.exports = 42' > "$SMOKE_DIR/pkg/index.js"
(
  cd "$SMOKE_DIR/pkg"
  HOME="$SMOKE_DIR/home" npm pack --pack-destination "$SMOKE_DIR" --json >/dev/null
  HOME="$SMOKE_DIR/home" npm publish --dry-run --json >/dev/null
)
(
  cd "$SMOKE_DIR/install-dir"
  echo '{"name":"smoke-installer","version":"1.0.0","private":true}' > package.json
  HOME="$SMOKE_DIR/home" npm install --offline --no-audit --no-fund --ignore-scripts "$SMOKE_DIR/pkg" >/dev/null
  node -e "if (require('umba-npm-smoke') !== 42) process.exit(1)"
)
(
  cd "$SMOKE_DIR/install-tgz"
  echo '{"name":"smoke-installer-tgz","version":"1.0.0","private":true}' > package.json
  HOME="$SMOKE_DIR/home" npm install --offline --no-audit --no-fund --ignore-scripts "$SMOKE_DIR/umba-npm-smoke-1.0.0.tgz" >/dev/null
  node -e "if (require('umba-npm-smoke') !== 42) process.exit(1)"
)
echo "npm smoke tests passed."

# ---------------------------------------------------------------------------
# 3. Re-point symlinks to fixed copies already present in the upstream store.
# ---------------------------------------------------------------------------
node - "$APP_ROOT" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const root = process.argv[2];
const store = path.join(root, 'node_modules', '.bun');
const esbuildArch = { arm64: 'linux-arm64', x64: 'linux-x64' }[process.arch];
if (!esbuildArch) throw new Error(`Unsupported architecture: ${process.arch}`);
const replacements = [
  ['@fastify+static@8.3.0', '@fastify+static@10.1.2'],
  ['engine.io@6.5.5+759ce506b1ed1a42', 'engine.io@6.6.13+759ce506b1ed1a42'],
  ['fast-xml-parser@5.2.5', 'fast-xml-parser@5.12.1'],
  ['ws@8.17.1', 'ws@8.23.2'],
  ['ws@8.21.3', 'ws@8.23.2'],
  ['esbuild@0.25.0', 'esbuild@0.28.1'],
  [`@esbuild+${esbuildArch}@0.25.0`, `@esbuild+${esbuildArch}@0.28.1`],
];
for (const [, target] of replacements) {
  if (!fs.existsSync(path.join(store, target))) {
    throw new Error(`Expected fixed store entry is missing: ${target}`);
  }
}
let updated = 0;
function walk(dir) {
  let entries;
  try { entries = fs.readdirSync(dir, { withFileTypes: true }); } catch { return; }
  for (const entry of entries) {
    const full = path.join(dir, entry.name);
    if (entry.isSymbolicLink()) {
      const oldTarget = fs.readlinkSync(full);
      let newTarget = oldTarget;
      for (const [from, to] of replacements) {
        if (newTarget.includes(from)) newTarget = newTarget.split(from).join(to);
      }
      if (newTarget !== oldTarget) {
        fs.unlinkSync(full);
        fs.symlinkSync(newTarget, full);
        updated++;
      }
    } else if (entry.isDirectory()) {
      walk(full);
    }
  }
}
walk(path.join(root, 'node_modules'));
walk(path.join(root, 'packages'));
for (const [from, to] of replacements) {
  const oldPath = path.join(store, from);
  if (fs.existsSync(oldPath)) fs.rmSync(oldPath, { recursive: true, force: true });
  console.log(`Repointed store entry: ${from} -> ${to}`);
}
console.log(`Updated ${updated} symlink(s).`);
NODE

# ---------------------------------------------------------------------------
# 4. Verify patched versions and module loading before the build continues.
# ---------------------------------------------------------------------------
node - "$APP_ROOT" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');
const root = process.argv[2];
const store = path.join(root, 'node_modules', '.bun');
const esbuildArch = { arm64: 'linux-arm64', x64: 'linux-x64' }[process.arch];
if (!esbuildArch) throw new Error(`Unsupported architecture: ${process.arch}`);

const replaced = [
  ['simple-git@3.36.0+759ce506b1ed1a42', 'simple-git', '4.3.0'],
  ['@simple-git+argv-parser@1.1.1', '@simple-git/argv-parser', '3.1.3'],
  ['axios@1.20.0+302f8eed98f6f908', 'axios', '1.21.0'],
  ['mammoth@1.11.0', 'mammoth', '1.12.3'],
  ['tar@6.2.1', 'tar', '8.2.3'],
  ['tar@7.5.24', 'tar', '8.2.3'],
  ['esbuild@0.28.1', 'esbuild', '0.28.1'],
  [`@esbuild+${esbuildArch}@0.28.1`, `@esbuild/${esbuildArch}`, '0.28.1'],
];
for (const [entry, inner, version] of replaced) {
  const pkgPath = path.join(store, entry, 'node_modules', inner, 'package.json');
  const pkg = JSON.parse(fs.readFileSync(pkgPath, 'utf8'));
  if (pkg.version !== version) {
    throw new Error(`${pkgPath}: expected ${version}, found ${pkg.version}`);
  }
}
const removals = [
  '@fastify+static@8.3.0',
  'engine.io@6.5.5+759ce506b1ed1a42',
  'fast-xml-parser@5.2.5',
  'ws@8.17.1',
  'ws@8.21.3',
  'esbuild@0.25.0',
  `@esbuild+${esbuildArch}@0.25.0`,
];
for (const removed of removals) {
  if (fs.existsSync(path.join(store, removed))) {
    throw new Error(`Old vulnerable store entry still present: ${removed}`);
  }
}

const apiRequire = createRequire(path.join(root, 'packages/server/api/package.json'));
for (const mod of ['axios', 'simple-git', 'mammoth', '@fastify/static', 'fast-xml-parser']) {
  apiRequire(mod);
}
if (typeof apiRequire('simple-git').simpleGit !== 'function') {
  throw new Error('simple-git simpleGit export is missing');
}

const sandboxRequire = createRequire(path.join(root, 'packages/server/sandbox/package.json'));
const esbuild = sandboxRequire('esbuild');
const esbuildMain = fs.realpathSync(sandboxRequire.resolve('esbuild'));
const esbuildVersion = JSON.parse(
  fs.readFileSync(path.resolve(path.dirname(esbuildMain), '..', 'package.json'), 'utf8')
).version;
if (esbuildVersion !== '0.28.1') {
  throw new Error(`Sandbox esbuild resolved version ${esbuildVersion}, expected 0.28.1`);
}
const transformed = esbuild.transformSync('const answer = 42', { loader: 'js' });
if (!transformed || !String(transformed.code).includes('42')) {
  throw new Error('esbuild transform smoke test failed');
}

const socketRequire = createRequire(path.join(store, 'socket.io@4.7.5+759ce506b1ed1a42/node_modules/socket.io/package.json'));
socketRequire('engine.io');
const engineRequire = createRequire(path.join(store, 'engine.io@6.6.13+759ce506b1ed1a42/node_modules/engine.io/package.json'));
engineRequire('ws');

const awsXmlRequire = createRequire(path.join(store, '@aws-sdk+xml-builder@3.972.0/node_modules/@aws-sdk/xml-builder/package.json'));
awsXmlRequire('fast-xml-parser');
const xmlVersion = JSON.parse(fs.readFileSync(
  fs.realpathSync(path.join(store, '@aws-sdk+xml-builder@3.972.0/node_modules/fast-xml-parser/package.json')), 'utf8'
)).version;
if (xmlVersion !== '5.12.1') throw new Error(`@aws-sdk/xml-builder resolved fast-xml-parser@${xmlVersion}`);

const bullRequire = createRequire(path.join(store, '@bull-board+fastify@6.10.1/node_modules/@bull-board/fastify/package.json'));
bullRequire('@fastify/static');
const staticVersion = JSON.parse(fs.readFileSync(
  fs.realpathSync(path.join(store, '@bull-board+fastify@6.10.1/node_modules/@fastify/static/package.json')), 'utf8'
)).version;
if (staticVersion !== '10.1.2') throw new Error(`@bull-board/fastify resolved @fastify/static@${staticVersion}`);

for (const entry of ['node-gyp@8.4.1+759ce506b1ed1a42', 'sqlite3@5.1.7+759ce506b1ed1a42', 'redis-memory-server@0.15.0+759ce506b1ed1a42']) {
  const req = createRequire(path.join(store, entry, 'node_modules', entry.split('@')[0], 'package.json'));
  const tar = req('tar');
  if (typeof tar.extract !== 'function') {
    throw new Error(`tar.extract is unavailable from ${entry}`);
  }
}

const npmTarVersion = JSON.parse(fs.readFileSync(
  '/usr/local/lib/node_modules/npm/node_modules/tar/package.json', 'utf8'
)).version;
if (npmTarVersion !== '8.2.3') {
  throw new Error(`npm bundled tar is ${npmTarVersion}, expected 8.2.3`);
}

console.log('Runtime dependency verification passed.');
NODE

echo "Runtime dependency patching complete."
