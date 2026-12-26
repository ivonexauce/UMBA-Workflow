# Notices & Third-Party Licenses

UMBA Workflow is based on **Activepieces open-source software (Community Edition, v0.95.0)**,
developed by Activepieces Inc. and licensed under the [MIT License](https://github.com/activepieces/activepieces/blob/0.95.0/LICENSE).

## UMBA Workflow

Copyright (c) 2026 UMBA Consulting Engineers

UMBA Workflow (the rebranding, landing page, documentation, and deployment
configuration in this repository) is licensed under the MIT License. See the
repository [LICENSE](LICENSE) file.

## Activepieces (upstream)

The web and core packages in this repository are derived from Activepieces
0.95.0, licensed under the MIT License. Upstream copyright and attribution are
preserved and not removed.

Source: https://github.com/activepieces/activepieces (tag 0.95.0)

## Enterprise embed SDK (not committed)

The `packages/ee/` directory contains the Enterprise-licensed Activepieces
embed SDK. It is **not committed to this repository** (see `.gitignore` and
`.dockerignore`) and is fetched at build time by `scripts/fetch-embed-sdk.sh`
from the upstream tag 0.95.0. Its license is the Activepieces Enterprise
license (see `packages/ee/LICENSE` after fetching). Do not redistribute the SDK
beyond what the Enterprise license permits.

See `packages/ee/LICENSE` for its full terms.

## Trademarks

- "Activepieces" is a trademark of Activepieces Inc.
- "UMBA Workflow" and "UMBA Consulting Engineers" are names of UMBA Consulting
  Engineers.

## Third-party notices

This product includes software developed by the Activepieces contributors and
various open-source dependencies. See `bun.lock` and each package's
`package.json`/`LICENSE` files for dependency license details.
