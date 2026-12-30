# Workflow Sandbox Architecture and Threat Model — UMBA Workflow

**Status:** Design proposal — **not implemented**.  
**Branch:** `feature/umba-workflow-rebrand`  
**Date:** 2026-12-29  
**Review status:** Revised after an independent AI-agent security architecture review on 2026-12-29 (see Section 10). No human security assessment has been performed.  
**Scope:** Future public / untrusted multi-tenant workflow execution isolation for UMBA Workflow (Activepieces CE v0.95.0 base).  
**Decision:** Public, multi-tenant, or untrusted workflow execution remains **BLOCKED** until this design (or an equivalent) is implemented, tested, independently assessed, and a new pre-release audit is completed.

---

## 1. Executive Summary

UMBA Workflow currently executes workflows with `AP_EXECUTION_MODE=UNSANDBOXED`. Workflow code (Code steps and piece code) runs in the worker process with access to the worker's environment secrets (`AP_POSTGRES_PASSWORD`, `AP_ENCRYPTION_KEY`, `AP_JWT_SECRET`, OAuth/client secrets), the internal Compose network (PostgreSQL, Redis, API), and the shared writable cache volume. Phase 2 Compose hardening (non-root `node`, read-only root filesystem, `cap_drop: ALL`, `no-new-privileges`, tmpfs `/tmp`, resource limits, internal database/Redis network) reduces host-breakout and denial-of-service risk but **does not isolate workflow code from the worker's secrets, network, or other tenants' runs**. It is a private-pilot / trusted-single-organization control only.

For public or multi-tenant operation, workflow execution must move into an **ephemeral, least-privilege execution sandbox** that is separated from the control plane and from all persistent state:

1. **One sandbox per step execution** (no reuse across tenants, runs, or steps), launched on a dedicated execution node pool with a **gVisor (`runsc`)** or **Firecracker microVM** runtime class.
2. **No direct network path** from a sandbox to PostgreSQL, Redis, the API control plane, other sandboxes, or cloud metadata endpoints. All outbound traffic goes through an **identity-aware egress proxy** with per-tenant/per-piece allowlists and logging; Code steps are **offline by default**.
3. **No long-lived credentials in the sandbox.** Secrets are held by a credential broker and injected per request via an egress auth proxy, or issued as short-lived, run/step-scoped capability tokens. Database/JWT/encryption keys never enter a sandbox.
4. **No persistent writable storage.** Read-only root filesystem and read-only pinned runtime image; `tmpfs` scratch only; results returned through a bounded result channel; bounded output/artifact uploads with tenant quota.
5. **Hard resource and time limits** enforced by cgroups v2 and the orchestrator (CPU, memory, pids, ephemeral disk, wall-clock timeout, request/log/output caps, concurrency quotas per tenant and globally).
6. **Deterministic cleanup and revocation** on success, failure, timeout, or node loss, with TTL reapers and orphan reconciliation.
7. **Abuse controls** at the control plane and egress layer: registration/invite controls, rate limits, webhook replay protection, SSRF and private-IP/metadata denial, egress policy enforcement, anomaly detection, per-tenant kill switches.

This document defines the target architecture, trust boundaries, threat model, control requirements, phased implementation plan, and acceptance tests. It intentionally does **not** modify runtime behavior in Phase 2.

---

## 2. Current State (As-Built) and Why It Is Insufficient

| Area | Current implementation | Gap for public / multi-tenant |
|---|---|---|
| Execution mode | `AP_EXECUTION_MODE=UNSANDBOXED`; Code steps and pieces run in the worker process | Workflow code shares the worker process, environment, and filesystem |
| Secrets | Worker loads `.env`: DB password, encryption key, JWT secret, optional OAuth/API keys | Any workflow can read `process.env` and exfiltrate all deployment secrets |
| Network | Worker attached to `edge` (internet) and internal `backend` (PostgreSQL, Redis); can reach `app:80` | Workflow code can query/alter the database, poison Redis queues, call internal APIs, and scan the internet |
| Storage | Shared `umba_workflow_cache` volume mounted read-write in app and worker | Workflow code can read/modify other runs' and tenants' cached data |
| Host | Non-root `node` uid 1000, no Docker socket, `read_only` rootfs, `cap_drop: ALL`, `no-new-privileges`, tmpfs `/tmp`, cgroup limits | Mitigates host escape/DoS only; no intra-worker or inter-tenant isolation; a workflow can still DoS the worker process and all runs on it |
| Multi-tenancy | Single deployment/trust domain; projects are authorization scopes, not isolation boundaries | No per-tenant runtime, network, storage, or quota isolation |
| Upstream sandbox options | Engine defines `UNSANDBOXED`, `SANDBOX_PROCESS`, `SANDBOX_CODE_ONLY`, and `SANDBOX_CODE_AND_PROCESS`; upstream also exposes `NETWORK_MODE` (`STRICT`/`UNRESTRICTED`), `SSRF_ALLOW_LIST`, `REUSE_SANDBOX`, `SANDBOX_MEMORY_LIMIT`, and `SANDBOX_PROPAGATED_ENV_VARS` | Process-level sandboxing within the worker container is not a sufficient security boundary for hostile multi-tenant code; it is not configured or validated here. Any warm/reused sandbox pool (`REUSE_SANDBOX`) is forbidden for untrusted tenants. |
| API-side piece execution | Piece metadata/action/trigger listings, dynamic prop options, connection tests, OAuth flows, webhook validation, polling triggers, and test-step/flow validation execute piece code in the API/app process | API-side piece execution sits outside the worker sandbox today and must be moved to sandboxes or disabled for untrusted tiers before public launch (Sections 4.1 and 6) |

**Conclusion:** No configuration flag or container-level control makes the current worker or API host safe for untrusted workflow authors or public multi-tenant hosting. Public release requires an architectural change to workflow execution, not only configuration hardening.

---

## 3. Goals, Non-Goals, and Assumptions

### Goals

- Prevent workflow code and malicious/compromised pieces from:
  - reading deployment or other tenants' secrets;
  - accessing PostgreSQL, Redis, the API, other sandboxes, or cloud metadata;
  - persisting across executions or reading other executions' files;
  - exhausting host/tenant resources or disrupting other tenants;
  - reaching arbitrary internet destinations beyond the tenant's approved policy.
- Preserve supported workflow functionality: Code steps (JavaScript/TypeScript with pure-JS packages), piece actions/triggers, HTTP/API calls, OAuth connections, and scheduled/webhook triggers.
- Provide auditable, attributable execution and egress logs per tenant/run/step.
- Fail closed: if sandbox launch, policy enforcement, or credential injection fails, the step fails rather than falling back to unsandboxed execution.
- Support phased delivery: near-term private-pilot hardening, then a production sandbox platform.

### Non-goals (this phase)

- Implementing or deploying the sandbox (design only in Phase 2).
- Protecting against a compromised control plane, database administrator, or host root (covered by separate infrastructure controls outside this document).
- Hard real-time or GPU execution.
- Eliminating all side-channel risk; microVM isolation is the target for strongly hostile tenants.
- Public release approval: still requires a new independent pre-release audit.

### Assumptions

- Target deployment moves to a container orchestrator (Kubernetes recommended) or an equivalent scheduler with cgroup v2, seccomp/AppArmor, NetworkPolicy, and a sandbox runtime (gVisor `RuntimeClass` or Kata/Firecracker).
- The workflow control plane (API, database, queue, UI) remains the trusted authority and is operated by the service provider.
- **Tenant definition:** a tenant is the billing and security boundary (a hosted organization, or an Activepieces platform/workspace owning projects). A project is only an authorization scope inside a tenant and is not, by itself, an isolation boundary. Quotas, egress policy, credentials, and audit records are attributed to the tenant with project/flow as sub-scopes.
- Each tenant is identified by a stable tenant ID and authenticated for all control-plane actions.
- Sandbox nodes run a minimal, immutable OS and are dedicated to untrusted execution (tainted node pool).
- The orchestrator/cloud provider may impose network egress controls (NAT, firewall) as defense in depth.

---

## 4. Reference Architecture

### 4.1 Components

| Component | Trust level | Responsibility |
|---|---|---|
| API / Control Plane | Trusted | AuthN/Z, tenant/project management, flow CRUD/validation, encryption of connection secrets, run lifecycle, quotas, audit log. Does **not** execute tenant-authored Code steps, but today it still runs API-side piece code paths (piece metadata/action/trigger listings, dynamic prop options, connection tests, OAuth flows, webhook validation, polling triggers, test-step/flow validation, AI/agent tools). Those paths must be enumerated and moved to sandboxes or disabled for untrusted tiers before public launch. |
| PostgreSQL + Redis | Trusted data plane | Persistent state and queues. Reachable only from API/worker-orchestrator, never from sandboxes. Use separate credentials/ACLs per component; no DB creds in executor. |
| Worker Orchestrator | Trusted (no tenant code) | Dequeues jobs, loads immutable flow version/inputs, enforces per-run limits, mints short-lived execution capabilities, creates sandbox, relays start/control, collects bounded output, records result/usage. Runs on management network; has no tenant code execution path. It is the most privileged execution component: it must not hold `AP_ENCRYPTION_KEY` or long-lived connection secrets, and its Kubernetes RBAC is scoped to sandbox create/delete/watch in the sandbox namespace only. |
| Sandbox Runtime | Untrusted (hostile code) | Ephemeral per-step isolated environment running the engine/step code. No persistent volumes, no host namespaces, no service account token, no Docker socket. |
| Egress Proxy | Trusted enforcement point | Only network path out of sandboxes. Enforces per-tenant/per-piece domain/IP/port allowlists, blocks metadata/private/link-local/special-use IPs and DNS rebinding, injects credentials for allowed destinations in broker-managed HTTP mode, logs requests with run/tenant identity. Supports two explicit modes (Section 4.4). |
| Credential Broker | Trusted | Holds decrypted connection secrets/API keys and OAuth refresh tokens; issues short-lived scoped tokens or injects per-destination auth headers via the egress proxy. Secrets never enter sandbox code where the protocol allows; policy is derived only from orchestrated dispatch plus the immutable flow version, never from sandbox-supplied destination/policy. |
| Artifact/Result Service | Trusted, narrow | Accepts bounded structured results/logs/artifacts from orchestrator/sandbox as **untrusted input**: schema-validates, sanitizes, size-caps, rejects forged/out-of-run messages, scans/quarantines artifacts, encrypts at rest, serves to API with tenant authorization. |
| Sandbox Nodes | Dedicated, tainted | Minimal immutable OS, gVisor or Kata/Firecracker-capable, no other workloads, read-only host root, monitored/patched. **Zero cloud workload identity on sandbox pods** (no instance role or service-account token); image pulls use kubelet/node or pre-pull via orchestrator, and node IMDS is disabled or firewalled. Dedicated nodes are mandatory; node host-root compromise can still expose co-located sandbox memory, so microVM/confidential computing is required before stronger isolation claims. |

### 4.2 Execution Flow

```text
Tenant author ──HTTPS──▶ API/UI (control plane) ──▶ PostgreSQL / Redis queue
                                   │                         │
                                   │ validated flow, quotas  │ EXECUTE job
                                   ▼                         ▼
                              Worker Orchestrator (no tenant code)
                                   │ 1. load flow version, inputs, limits
                                   │ 2. mint short-lived execution capability (aud, run, step, exp)
                                   │ 3. create sandbox Pod/microVM (gVisor/Firecracker)
                                   │    - read-only rootfs + pinned image digest
                                   │    - tmpfs /tmp + /workspace, size limits
                                   │    - no service account token, no host mounts
                                   │    - egress: only to sandbox gateway / egress proxy
                                   ▼
                    ┌──────────────────────────────────────────────┐
                    │ Ephemeral Sandbox (1 per step execution)     │
                    │  engine runtime + step code + pure-JS deps   │
                    │  cgroup: CPU/mem/pids/ephemeral-storage      │
                    │  seccomp RuntimeDefault, no caps, non-root   │
                    └───────────────┬──────────────────────────────┘
                                    │ results/logs (bounded, via orchestrator
                                    │ gateway or vsock/result channel)
                                    ▼
                              Orchestrator ──▶ Result/Artifact Store ──▶ API/UI
                                    │
       optional outbound API calls  └──▶ Egress Proxy (allowlist + auth injection + logs) ──▶ Internet
```

### 4.3 Sandbox Isolation Specification (required)

- **Runtime:** gVisor (`runsc` RuntimeClass) minimum; microVM isolation (Kata Containers with Firecracker, or a dedicated microVM orchestrator) for high-assurance/hostile tenants. Firecracker is a VMM, not a Kubernetes RuntimeClass by itself. No `runc`-only sandboxing on shared nodes for untrusted code. Validate Node.js/native-module compatibility and cold-start cost per runtime; gVisor's KVM platform still depends on the host kernel.
- **One sandbox per step execution:** A fresh sandbox is created for every step/run attempt. No filesystem, process, network, or cache reuse between tenants, runs, or steps. Retries get fresh sandboxes unless idempotency requires otherwise.
- **Kernel/host boundary:** no `hostPID`, `hostNetwork`, `hostIPC`, no `hostPath`, no `/var/run/docker.sock` or container runtime sockets, no privileged mode, no added capabilities, `allowPrivilegeEscalation: false`, `no-new-privileges`.
- **User:** non-root, ephemeral UID/GID (or user namespace mapping), read-only root filesystem, writable `tmpfs` only at `/tmp` and `/workspace` (`nosuid,nodev,noexec` where execution of dynamically generated binaries is not needed; engine code runs from read-only image or a controlled in-memory/tmpfs loader).
- **Image:** pinned by digest, minimal, no compilers/package managers unless the step build occurs in a separate builder sandbox with identical isolation and no runtime secrets; no mutable `:latest`.
- **Service account / cloud identity:** `automountServiceAccountToken: false`; **zero cloud workload identity** on sandbox pods (no instance role, no metadata credentials); image pulls go through the kubelet/node or an orchestrator pre-pull, not sandbox pod identity. Node IMDS must be disabled or firewalled (IPv4 and IPv6), with network denial for `169.254.169.254`, `fd00:ec2::254`, and other provider metadata endpoints. If a workflow needs cloud APIs, use a tenant-scoped short-lived token via the credential broker.
- **Seccomp/AppArmor/SELinux:** `seccompProfile: RuntimeDefault` or custom minimal profile; AppArmor/SELinux confined profile; drop all capabilities; `readOnlyRootFilesystem: true`. Note that AppArmor/seccomp are partly redundant under gVisor but remain defense-in-depth and mandatory under microVM/Kata.
- **Node trust boundary:** dedicated tainted nodes with admission control preventing non-sandbox workloads. A host-root/node compromise can potentially read in-flight sandbox process memory of co-located tenants under user-space runtimes; this residual must be stated to customers, and microVM/confidential-computing options offered where unqualified tenant isolation is required.
- **No shared volumes:** per-run scratch is `emptyDir`/tmpfs destroyed with pod/VM; persistent artifacts only via the artifact service. The app cache volume is never mounted in sandboxes.
- **Naming/labels:** every sandbox carries tenant, project, run, step, attempt, policy version labels; orchestrator/audit uses labels for enforcement and cleanup.

### 4.4 Network and Egress Isolation

- **Default deny:** sandbox NetworkPolicy denies all ingress and egress except:
  1. DNS only to the proxy-controlled resolver if the chosen proxy mode requires it (default: **no direct DNS from sandboxes** — the proxy resolves hostnames on the sandbox's behalf);
  2. egress to the Egress Proxy on its dedicated port (mTLS plus per-run capability token);
  3. a narrow result/control channel (preferably not general L3 network: containerd attach/vsock or a gateway with mTLS and per-run token).
- **Deny non-public destinations after canonicalization:** allow only globally routable unicast destinations. Normalize every address; reject if **any** resolved A/AAAA record is disallowed; connect only to the pinned resolved IP; re-evaluate on every redirect. Denied ranges include at minimum:
  - IPv4: `0.0.0.0/8`, `10.0.0.0/8`, `100.64.0.0/10` (CGNAT, includes Alibaba metadata `100.100.100.200`), `127.0.0.0/8`, `169.254.0.0/16` (link-local/metadata), `172.16.0.0/12`, `192.0.0.0/24`, `192.168.0.0/16`, `198.18.0.0/15`, `224.0.0.0/4` (multicast), `240.0.0.0/4` (reserved/broadcast).
  - IPv6: `::/128`, `::1/128`, `fc00::/7` (ULA), `fe80::/10` (link-local), `ff00::/8` (multicast), `64:ff9b::/96` and `64:ff9b:1::/48` (NAT64), `2002::/16` (6to4), `::ffff:0:0/96` (IPv4-mapped; canonicalize and apply IPv4 rules), plus provider metadata `fd00:ec2::254`.
  - Internal cluster ranges: PostgreSQL/Redis, API service ClusterIPs, pod CIDRs, node IPs and kubelet ports, Kubernetes API server, service mesh control planes, and control-plane/data namespaces. Loopback is local to the sandbox only.
- **DNS:** no direct DNS from sandboxes by default; the proxy resolves and pins hostnames. If an in-sandbox resolver is required for compatibility, only the policy resolver is reachable; block DoH/DoT and arbitrary resolver protocols, enforce query rate/size limits, and treat DNS as an exfiltration channel (tunneling detection/blocking). Block DNS rebinding at the proxy and pin resolved addresses.
- **Egress proxy modes (explicit):**
  - **A. Broker-managed HTTP mode:** the sandbox sends HTTP requests to the proxy over mutually authenticated TLS; the proxy enforces tenant/piece policy on host, port, method, and path, injects connection credentials, validates the origin certificate, and returns responses. Redirects and headers are handled by the proxy: re-evaluate policy on every hop, strip injected auth/cookies on cross-origin redirects, cap redirect count, reject HTTPS→HTTP downgrade, reject sandbox-supplied `Host`/header overrides and CRLF injection, and verify SNI/Host consistency (domain fronting). Without TLS interception, HTTPS policy not mediated by this mode is host/port-only and response DLP is impossible.
  - **B. Opaque CONNECT mode:** host:port allowlist only; the proxy cannot inject credentials, inspect path/method, or filter responses. Restrict this mode to allowlisted pieces/SDKs that require raw TLS/WebSocket, and never describe it as providing credential injection or method/path policy.
  - Deny non-443/80 by default; block SMTP/IRC/SSH/tor/proxy protocols and raw sockets.
- **Credential injection boundary:** broker-side header injection works only in mode A with a credential-reference/placeholder mechanism plus an enforced mediated HTTP client. Pieces that call `fetch`/SDK directly must be adapted or network-constrained so direct egress is impossible and only the proxy path carries credentials. For connectors requiring local signing secrets, use short-lived broker-issued secrets (Section 4.5).
- **Code steps:** network **disabled by default**. Egress can be enabled only through an explicitly allowlisted destination policy approved by an administrator/plan/trust-tier — not tenant self-service arbitrary internet. Default public tiers have no raw internet.
- **Traffic accounting:** per-run and per-tenant ingress/egress byte limits, request counts, connection rate limits, DNS query limits; per-tenant kill switch and quarantine. Per-tenant/per-tier egress identities reduce shared-proxy reputation coupling.

### 4.5 Credential Isolation

Threat: any secret readable by sandbox code can be exfiltrated to an allowed/abused destination. Therefore:

- **Never inject** deployment secrets (`AP_POSTGRES_PASSWORD`, `AP_JWT_SECRET`, `AP_ENCRYPTION_KEY`, queue creds, storage keys, cloud instance roles) into sandboxes.
- **Connection credentials (OAuth tokens, API keys):** stored encrypted in DB (per-tenant envelope encryption with keys in KMS); decrypted only in the credential broker; for HTTP-based pieces, the egress proxy adds `Authorization`/custom headers based on the run's short-lived capability and destination binding, so raw secrets are not present in sandbox memory. Pieces receive an opaque credential reference/placeholder (not a secret) and must use the mediated HTTP client; unmodified pieces that bypass it are constrained by network policy to the proxy only. If a piece/library requires the secret locally (e.g., SDK signing with client secret), issue a **one-step, one-destination, short-TTL** token or ephemeral secret through an authenticated broker call, redact logs, and prefer broker-side request signing where possible; document the residual risk and restrict such connectors to a verified allowlist.
- **Broker authority and capability binding:** policy is derived solely from the orchestrator dispatch plus the immutable flow version and tenant policy — never from sandbox-supplied destination, headers, or policy. The short-lived capability token is bound to run/step/attempt/tenant/connection/destination/method and audience, is unusable for control-plane APIs, and is revoked on completion/timeout.
- **OAuth refresh handling:** the broker owns OAuth refresh; refresh tokens never enter sandboxes. Access tokens are minted/refreshed server-side and injected only at the proxy.
- **Header protection:** the proxy owns credential headers; sandbox-supplied `Authorization`/cookie/Host overrides and CRLF sequences are rejected, and cross-origin redirects strip injected credentials.
- **Tenant isolation of tokens:** credentials lookup is bound to tenant/project/connection IDs validated by the control plane at dispatch; sandbox cannot request another tenant's connection.
- **Secret redaction:** logs/trace capture strip known secret patterns and connection values; never print request headers containing auth material. No plaintext secrets are persisted in sandbox scratch, result channels, or artifacts.
- **Rotation & revocation:** per-tenant connection rotation; revoking a connection prevents new sandbox capability minting; short token TTL bounds exposure. Document the compromise blast radius of the proxy/broker, including rotation and incident response.

### 4.6 Filesystem and Data Isolation

- Read-only root filesystem; no host paths, no shared caches between tenants/runs.
- Writable scratch (`/tmp`, `/workspace`): `tmpfs` is memory-backed and charged to the container memory cgroup, so it must either be counted inside the memory budget (e.g., 256 MiB memory total with at most 64 MiB tmpfs) or replaced by a disk-backed `emptyDir` with `sizeLimit` accounted under `ephemeral-storage` limits. Account for node disk exhaustion, kubelet log rotation, and image-cache growth; scratch is destroyed with the sandbox.
- Per-run inputs delivered read-only (or via stdio/result channel), bounded in size (input cap enforced by API/orchestrator).
- Outputs collected through orchestrator/result service as untrusted input with strict schema/size caps (reject malformed/oversized/out-of-run messages, sanitize control characters/ANSI in logs); no direct write to shared storage.
- Persistent artifacts go through API authorization, scanning (malware/content type, zip-bomb/decompression limits, quarantine on detection), encryption at rest, and per-tenant quota; never mounted as arbitrary filesystem into other sandboxes.
- Image/package caches: immutable, content-addressed package layers pre-baked or fetched via registry proxy with integrity verification; no cross-tenant mutable cache. Build step for Code dependencies runs in a sandbox with network restricted to the package proxy, then artifact is passed read-only to the run sandbox.

### 4.7 Resource and Time Limits

Enforced at multiple layers (control plane admission, orchestrator, cgroup, proxy):

| Limit | Suggested default | Enforcement |
|---|---|---|
| Step wall-clock timeout | 60 s (tier max 300 s; absolute 900 s) | Orchestrator timer + SIGTERM/SIGKILL; sandbox killed |
| Flow run timeout | 10 min default; tier cap | Orchestrator/API plus pod `activeDeadlineSeconds` backstop |
| CPU | 0.5–1 vCPU per sandbox, burst-limited; tenant CPU quota | cgroup v2 `cpu.max`, orchestrator admission |
| Memory | 256–512 MiB per sandbox **including tmpfs** | cgroup v2 `memory.max`; OOM kills sandbox |
| PIDs / threads | 128 | `pids.max` |
| Ephemeral disk | 256 MiB disk-backed `emptyDir` with `sizeLimit` (or tmpfs inside the memory budget) + 128 MiB logs/artifacts; node ephemeral-storage accounting and kubelet log rotation | `emptyDir.sizeLimit`, ephemeral-storage limits, kubelet eviction |
| Per-run cumulative budget | Max steps/sandbox launches (e.g., 200), total CPU-seconds (e.g., 600 s), total egress bytes/requests (e.g., 100 MiB / 1,000), total artifact bytes; tenant cost budget | Orchestrator accounting, admission rejects over-budget runs |
| Log/stdout/stderr | 1 MiB per step (truncate/fail), sanitized against log injection/ANSI | Orchestrator stream cap |
| Output payload | 5 MiB structured output; schema-validated; artifacts separate with tenant quota | Result service/API schema |
| Egress | Per-run request count/bytes; per-tenant bandwidth/conn rate | Egress proxy rate limits |
| Concurrency | Per-tenant max concurrent sandboxes (e.g., 2–10 by plan); global capacity + fair queue | Orchestrator admission/queue |
| Retries | Bounded exponential backoff; no infinite retry loops | Orchestrator/queue |
| Webhooks/API | Per-IP/tenant rate limits, payload size limits, replay window | API gateway/control plane |

- **Cancellation:** user cancel or admin kill switch terminates sandbox promptly; queued jobs dropped.
- **Pod deadline backstop:** every sandbox pod/microVM has `activeDeadlineSeconds` (and a TTL owner reference) independent of orchestrator timers, so a wedged orchestrator cannot leave code running indefinitely.
- **Cumulative budgets:** step timeout and concurrency limits alone do not stop loops/subflows/retries from launching thousands of sandboxes or consuming unbounded CPU-seconds; the orchestrator enforces per-run and per-tenant cumulative budgets and records usage for cost/quota enforcement.
- **Backpressure:** queue depth limits; tenant throttling; admission rejects with clear errors rather than degrading host.
- **Noisy-neighbor protection:** dedicated tainted sandbox node pool with reserved capacity, topology spread, anti-affinity, PodDisruptionBudgets for orchestrator/control plane, and per-node sandbox density caps.
- **Cold start and image cache:** pre-pull pinned sandbox images on sandbox nodes and measure cold-start latency SLO; image cache is node-local/read-only and never a reusable sandbox. A per-step sandbox for short steps has real cost/latency; capacity models must account for it, and warm sandbox reuse remains forbidden.

### 4.8 Cleanup and Lifecycle

1. **Create:** orchestrator generates unique run/step/attempt ID; creates pod/VM with TTL annotation and policy version.
2. **Initialize:** image digest verified; read-only inputs mounted/streamed; capability token issued with short TTL.
3. **Execute:** agent/engine executes within time limit; stdout/logs streamed with caps.
4. **Collect:** bounded result returned via orchestrator/result gateway as **untrusted input**: schema-validate, size-cap, sanitize logs, reject forged/out-of-run messages, and upload artifacts with audience-bound short-lived tokens through a narrow API. Malformed/oversized results fail the step without poisoning orchestrator state.
5. **Terminate:** sandbox deleted (force after grace period); scratch tmpfs/emptyDir destroyed; token revoked; secrets discarded.
6. **Cleanup verification:** TTL controller plus periodic reaper deletes orphaned sandboxes/VMs, volumes, network objects, node-local container writable layers, image cache beyond retention, and stale images; verify node disk/ephemeral-storage and kubelet log rotation; alert if any sandbox exceeds max lifetime or exits without termination record.
7. **Failure handling:** node loss, orchestrator crash, proxy outage, or timeout marks step failed (or retryable within policy) and still triggers deletion on recovery; no fallback to in-process/unsandboxed execution.
8. **Audit:** tamper-evident/append-only (WORM or hash-chained) audit records for sandbox create/start/end/delete, policy decisions (allow/deny), credential injection events (without secret values), egress summaries, operator actions, and resource kill reasons; tenant-scoped access, retention/PII limits, and per-tenant export.

### 4.9 Abuse Prevention and Tenant Governance

- **Identity and access:** invite-only/SSO for hosted service; email verification; role-based access (owner/admin/editor/runner/viewer); API tokens scoped and revocable; MFA for admins; *no open self-registration* for untrusted public tenants; plan/tier gating for network egress.
- **Rate limiting:** signup/login, flow execution, webhook ingress, websocket, API; per-IP and per-tenant; bot/CAPTCHA controls at edge.
- **Webhook security:** unguessable URLs are **not** authentication. Require per-flow HMAC/provider signature verification where supported, timestamp/nonce replay protection, payload size caps, per-flow and per-tenant run quotas, and optional IP allowlists; reject unsigned requests on plans that require signatures.
- **SSRF defense:** HTTP piece calls, API-side piece operations (dynamic options, connection tests, webhook validation, polling triggers), and the egress proxy deny private/link-local/special-use/metadata/internal destinations; block redirects to denied ranges; pin DNS; separate policy for on-prem connectors requiring explicit admin approval.
- **Content/abuse detection:** egress log anomaly detection (mining pools, mass scanning, spam/SMTP, high fan-out), output/artifact scanning, per-tenant quotas, abuse reports workflow, suspension/kill switch, legal terms.
- **Tenant trust tiers:** new/unverified tenants restricted (no external egress or strict allowlist, low quotas); elevated egress only after admin/review/plan approval — not tenant self-service.
- **Shared egress reputation:** per-tier/per-tenant egress identities and abuse handling so one tenant's abuse does not burn shared proxy IPs or block other tenants.
- **Supply chain:** piece catalog allowlist/signature verification; scope claims to what the CE build actually supports (bundled pieces plus Code-step packages; confirm before launch whether custom/private pieces or user-installed npm packages are enabled). Code step package installs only from a controlled npm proxy with lockfile/integrity; deny postinstall scripts or run build in a sandbox; block native binaries unless explicitly allowed; pin versions; verify SBOM/provenance at deploy. The sandbox runtime image itself needs an SBOM, signing, admission policy, and a CVE response cadence.
- **Operator/insider controls:** least-privilege operator roles, KMS separation, audited break-glass access, two-person approval for sensitive actions, no plaintext secret access in logs, and tenant-scoped access reviews.
- **Do not rely on obfuscation or client-side restrictions**; all authorization/limits server-side.
- **Incident response:** per-tenant kill switch, sandbox/node quarantine, token/connection revocation, forensic snapshot (subject to privacy policy), audit export, breach notification process.
- **Data protection/retention:** tenant-scoped access to runs/logs/artifacts, documented retention and deletion (including backup expiry), PII minimization, and operator-action auditing.

---

## 5. Threat Model

### 5.1 Assets

- Tenant workflow definitions, run inputs/outputs/logs, and artifacts.
- Stored connection credentials (OAuth tokens, API keys, basic auth) and signing secrets.
- Deployment secrets: DB password, Redis credentials, `AP_ENCRYPTION_KEY`, `AP_JWT_SECRET`, storage/cloud credentials, TLS keys.
- Control plane availability/integrity (API, DB, queue, scheduler).
- Host/kernel and sandbox node integrity; other tenants' sandboxes and data.
- Reputation/infrastructure abuse (spam, scanning, crypto-mining, DDoS).
- Supply chain integrity (base images, npm packages, piece code).

### 5.2 Actors and Trust Boundaries

| Actor | Trust | Capabilities |
|---|---|---|
| Anonymous internet | Untrusted | Can reach public endpoints (login, signup if enabled, webhooks, static site) and send arbitrary requests |
| Tenant author/editor (malicious or compromised) | Untrusted code author | Can create/edit flows, Code steps, install allowed packages, configure connections, trigger runs |
| Tenant viewer/runner | Low trust | Can view/trigger within project; must not access other tenants or secrets |
| Malicious/compromised piece or npm package | Untrusted code | Runs inside sandbox; attempts secret read, network abuse, escape |
| Egress destination / external API | Untrusted | Can return malicious payloads; target of exfiltration |
| Co-tenant | Untrusted | Shares infrastructure; must not read/write/affect other tenants |
| Operator/control-plane admin / insider | Trusted (high privilege) | Manages platform, secrets, and tenant data; least privilege, KMS separation, audited break-glass, and action auditing required |
| Compromised sandbox node / host root | Infrastructure boundary (can be hostile) | Node compromise must not yield long-lived control-plane secrets or persistent tenant data; however host root can potentially read co-located sandbox memory/in-flight data — dedicated nodes plus microVM/confidential computing are required for strong claims |
| Compromised orchestrator | Trusted component, high-value target | Can dispatch jobs and mint capabilities; must be least-privilege, hold no `AP_ENCRYPTION_KEY`, restrict RBAC to sandbox namespace, and validate untrusted flow/expression input |
| API-side piece execution path | Runs piece code in trusted API process today | Dynamic options, connection tests, webhook validation, polling triggers, metadata/actions listings, and OAuth can execute piece code with API privileges; must be sandboxed or disabled for untrusted tiers |
| Shared resolver / egress proxy cache | Trusted infrastructure | Cache poisoning or shared-IP reputation abuse could affect multiple tenants; isolate tenant policy state, validate responses, and monitor |

Trust boundaries: Internet → API/edge; API/control plane → worker orchestrator; orchestrator → sandbox; sandbox → egress proxy → Internet; control plane → database/queue; tenant → tenant. The API/control plane also crosses a trust boundary whenever it executes piece code or evaluates tenant-authored expressions for untrusted tenants.

### 5.3 Threats and Mitigations

| ID | Threat (STRIDE) | Scenario | Mitigation | Residual risk |
|---|---|---|---|---|
| T1 | Secret disclosure (I) | Malicious Code step reads `process.env` / files for DB password, encryption key, JWT secret, other tenants' tokens | No secrets in sandbox; worker/orchestrator separate; credential broker + short-lived scoped tokens; read-only minimal image; logs redaction | Broker/proxy compromise; connector requiring local secret (mitigate scoped ephemeral secret) |
| T2 | Internal network access (E) | Workflow connects to `postgres:5432`/`redis:6379`/API/kubelet/node/metadata to read/modify data or escalate | Default-deny NetworkPolicy; DB/Redis only on management network; deny full special-use/cluster/node/metadata ranges; egress proxy only; no service account token; cloud firewall/security group/eBPF backstop | Misconfigured CNI/policy; NetworkPolicy is L3/L4 and CNI-dependent; unpatched runtime CVE |
| T3 | Sandbox escape (E) | Kernel/container escape via crafted syscalls or runtime bug to host/node | gVisor/Kata-Firecracker microVM; seccomp/AppArmor; no caps; non-root; no host mounts/socket; minimal image; patched runtime; dedicated tainted nodes; admission control; node IMDS disabled | Zero-day in runtime/hypervisor; host-root node compromise can read co-located sandbox memory (use microVM/confidential computing for higher assurance) |
| T4 | Cross-tenant data access (I/T) | Read another run's files/cache/env/logs/artifacts or interfere with its sandbox | Per-step ephemeral sandbox; no shared writable volumes; tenant-scoped authz on API/artifacts; unique namespaces/network identities; encryption at rest; audit | Control-plane authz bug; storage-layer misconfiguration |
| T5 | Resource exhaustion / DoS (D) | Fork bomb, memory bomb, CPU loop, disk fill, endless logs, infinite retries, subflow/loop amplification, many concurrent runs | cgroup CPU/mem/pids/ephemeral storage; tmpfs counted in memory budget or disk-backed emptyDir; wall-clock timeout + `activeDeadlineSeconds`; per-run cumulative CPU/step/egress/artifact budgets; output/log caps; retry caps; admission quotas; fair queue; kill switch | Node-level saturation/ephemeral-storage eviction from many tenants within quota; capacity planning |
| T6 | Egress abuse / exfiltration (I/E) | Crypto-mining, port scanning, spam, DDoS, data exfiltration to attacker domain | Default-deny egress; per-tenant allowlists; Code step offline by default; no direct DNS; block full non-public/special-use ranges; host/port policy (HTTP mode adds method/path); rate/byte limits; logging/anomaly detection; kill switch; trust tiers; per-tenant egress identity | Allowed destination abuse (tenant's own API); opaque CONNECT is host/port-only; TLS SNI/IP ambiguity without inspection; response DLP not possible without interception |
| T7 | Credential misuse via connections (E) | Workflow uses tenant's OAuth token to call APIs beyond intended scope | Credential broker scoped per connection/destination/step; minimal OAuth scopes; broker owns refresh tokens; capability bound to destination/method; proxy-side injection only in mode A; audit per connection; revocation | Over-broad OAuth scopes; external API side effects not preventable by platform; local-secret connectors |
| T8 | Supply chain compromise (T) | Malicious npm package/piece runs install scripts, steals data, or alters flow behavior | Controlled registry proxy with allowlist + integrity lockfiles; build in disposable sandbox; block postinstall/network during build; pinned signed piece catalog; SBOM/signing/admission for sandbox images; CVE cadence; review new pieces | Zero-day in approved package; transitive dependency; CE support for custom/user packages must be confirmed |
| T9 | SSRF / metadata access (E/I) | HTTP request to `169.254.169.254`, internal services, CGNAT/NAT64/ULA addresses, redirects, or DNS rebinding | Egress proxy canonicalizes and resolves/pins, denies all non-global unicast and special-use ranges, re-checks every redirect, strips auth on cross-origin redirects, rejects Host/header/CRLF abuse/domain fronting; no direct DNS; node IMDS disabled; IPv6/IPv4-mapped checks | Cloud provider metadata proxy misconfiguration; approved on-prem connector paths; parser bugs in proxy |
| T10 | Persistent compromise (T/P) | Malware persists in cache/volume/node across runs | Ephemeral sandboxes, tmpfs/emptyDir, no shared cache; immutable images; node recycling; no host mounts; integrity monitoring; node disk/image cache cleanup | Node-level implant before detection; image supply chain compromise |
| T11 | Control-plane abuse (S/T/E) | Broken tenant authz, IDOR, webhook forgery, token theft, session hijack | Tenant/project-scoped authz checks on every object; mandatory HMAC/provider webhook signatures + replay protection + payload caps + quotas; strong session/token handling; rate limits; least-privilege service accounts; audit | Application vulnerabilities; stolen operator credentials (mitigate MFA) |
| T12 | Orphaned resources (D/I) | Crashed orchestrator leaves sandboxes running, tokens valid, volumes allocated | TTL annotations + `activeDeadlineSeconds` + reaper + finalizers; short token TTL; drain/eviction; orphan alerts; resource reconciliation including node disk/image cache | Reaper failure during control-plane outage |
| T13 | Queue/data plane compromise (T) | Workflow reaches Redis/DB via worker network and poisons jobs or reads encrypted creds | Remove DB/Redis access from execution entirely; orchestrator-only data-plane access; per-service creds/ACLs; network segmentation | Orchestrator/control-plane compromise (outside sandbox boundary) |
| T14 | Logging/telemetry leak (I) | Secrets/payloads leak in logs/traces or to third-party telemetry | Redaction, structured access-controlled logs, telemetry disabled/opt-in, data retention limits, no raw auth headers, sanitized untrusted output | Operator misconfiguration; third-party observability policy |
| T15 | Insider/operator secret access (I/E) | Operator reads tenant credentials, disables policy, or uses break-glass without attribution | Least-privilege roles, KMS separation, audited break-glass with approval, append-only audit, tenant-scoped access reviews, separation of duties | Colluding operators/cloud admin; KMS compromise |
| T16 | Orchestrator compromise / untrusted parsing (T/E) | Compromised orchestrator dispatches arbitrary jobs or parses malicious flow/expression data leading to secret access/code execution | No `AP_ENCRYPTION_KEY`/long-lived secrets in orchestrator; narrow Kubernetes RBAC scoped to sandbox namespace; sandbox admission control; strict schema validation and sandboxed evaluation of untrusted flow/expressions; egress restrictions; monitoring | Orchestrator RCE/bug; supply-chain compromise of orchestrator image |
| T17 | API-side piece execution / SSRF (E/I/T) | Piece code runs in API process through metadata/options/connection tests/OAuth/webhook validation/polling triggers; attacker-supplied URL fetches internal/metadata resources | Enumerate all API-side piece execution paths; move to sandboxes or disable for untrusted tiers before launch; SSRF-safe outbound HTTP client with deny ranges/redirect/DNS pinning; validate untrusted URLs; audit | Upstream piece code assumptions; incomplete enumeration; library-level SSRF |
| T18 | Result-channel and artifact abuse (T/D/I) | Forged/malformed/oversized results, log injection/ANSI, zip bombs, malware in artifacts poison logs/storage or exploit consumers | Authenticate result channel to run/step; schema-validate; size caps; sanitize logs; per-run artifact token/audience; decompression limits; scan/quarantine; reject out-of-run messages | Parser/consumer vulnerabilities; scanner false negatives |
| T19 | Shared resolver/proxy cache poisoning / egress reputation (T/D) | Poisoned resolver/proxy cache or shared proxy IP abuse affects other tenants | Per-tenant policy state; no shared mutable response cache; DNSSEC/validation where possible; per-tier/tenant egress identities; monitoring and abuse handling | Resolver/library vulnerabilities; shared infrastructure coupling |

### 5.4 Abuse cases explicitly considered

- Malicious tenant uploads code that tries to read worker env, connect to Postgres/Redis, call the app's internal admin API, scan the cluster, reach cloud metadata (including CGNAT/ULA/NAT64 endpoints), mine crypto, send spam, exfiltrate another tenant's data via shared cache, or exhaust CPU/memory/disk/ephemeral storage.
- Compromised third-party piece or npm dependency attempts the same from inside the sandbox or through API-side piece execution paths (dynamic options, connection tests, OAuth, polling/webhook validation, test step).
- External attacker abuses open signup/webhooks to create runs, forge payloads (unsigned/replayed webhooks), or amplify traffic.
- Tenant attempts to bypass egress allowlist via DNS, DoH/DoT/tunneling, IP literals, redirects, CONNECT tunneling, IPv6/IPv4-mapped/special-use addresses, Host header/CRLF/domain-fronting tricks, URL parsing tricks, or non-HTTP protocols; or tries to abuse credential injection across redirects.
- Tenant attempts to persist data or binaries in `/tmp`, cache, node disk, or shared volumes for later runs/tenants; or sends forged/malformed/oversized results, log-injection payloads, zip bombs, or malware artifacts.
- Operator/insider attempts to read tenant secrets or bypass policy without audit; compromised orchestrator dispatches malicious jobs or parses untrusted flow/expressions.

All are addressed by the isolation model above, with residual risks tracked in Section 9.

---

## 6. Activepieces Integration Approach

Upstream Activepieces exposes `ExecutionMode` values including `UNSANDBOXED`, `SANDBOX_PROCESS`, `SANDBOX_CODE_ONLY`, and `SANDBOX_CODE_AND_PROCESS`. Upstream also exposes execution-related settings such as `NETWORK_MODE` (`STRICT`/`UNRESTRICTED`), `SSRF_ALLOW_LIST`, `REUSE_SANDBOX`, `SANDBOX_MEMORY_LIMIT`, and `SANDBOX_PROPAGATED_ENV_VARS`. These are worker-local execution strategies and are **not** a substitute for per-execution infrastructure isolation, tenant credential separation, network policy, or quota enforcement. Relying on them alone would leave worker secrets/network shared and would not meet the multi-tenant boundary. Any warm/reused sandbox pool (`REUSE_SANDBOX`) is forbidden for untrusted tenants; `UNRESTRICTED` network mode and tenant-managed `SSRF_ALLOW_LIST` are not permitted for untrusted tiers.

**Other untrusted code paths:** piece code also executes in the API/app process today — piece metadata/action/trigger listings, dynamic prop options/dropdowns, connection tests, OAuth flows, webhook hook validation, polling triggers, test-step/flow validation, AI/agent tools, and tenant-authored expression/formula evaluation. The API is therefore **not** code-free for untrusted tenants until these paths are enumerated and moved to sandboxes or disabled for untrusted tiers.

Recommended integration layers (in order):

1. **Guardrails now (pre-implementation, private pilot):** keep `AP_EXECUTION_MODE=UNSANDBOXED` documented as trusted-only; refuse/flag public exposure and multi-user operation; apply the Phase 2 Compose hardening; keep DB/Redis off host ports; document worker trust assumptions. Keep the public-release blocker in reports/audit.
2. **Inventory and isolate API-side code paths:** enumerate every API/app-side piece-code execution path and expression evaluation; route them through the sandbox provider or disable them for untrusted tiers before public launch. Add tests for metadata/options/connection-test/webhook/polling/test-step paths.
3. **Split execution from orchestration:** separate worker roles so the component with network access to the queue/DB never evaluates tenant code. The orchestrator loads the job, gathers inputs, enforces run-level policy/quotas, and invokes an execution sandbox provider. Minimize orchestrator secrets (no `AP_ENCRYPTION_KEY`) and restrict its Kubernetes RBAC to the sandbox namespace.
4. **Sandbox provider adapter:** replace in-process step invocation with a provider interface `createSandbox(spec) -> execute(step) -> collectResult() -> destroy()`. Implement Kubernetes/gVisor (and optionally Kata/Firecracker microVM) providers. The step engine (or Code runner + piece runner) runs inside the sandbox image with a minimal agent that receives one step, inputs, and a scoped capability token; results/logs are returned over a narrow authenticated channel and treated as untrusted input.
5. **Step/run scope:** start with Code steps in sandbox (highest arbitrary-code risk), then move all piece actions/triggers (including hook and polling triggers) and API-side piece operations into sandboxes. For multi-tenant readiness, **all** workflow-authored and piece code must run in sandboxes or be disabled for untrusted tiers; do not leave piece execution in the trusted worker or API host.
6. **Credential broker + egress proxy:** deploy before exposing any tenant-supplied URLs/credentials; forbid direct internet from sandbox; integrate OAuth/connection storage with broker; broker owns refresh tokens; define the credential-reference/placeholder mechanism for unmodified pieces and an enforced mediated HTTP client; migrate existing connections/flows with rollback and re-issuance plan.
7. **Control-plane changes:** per-tenant quotas/plans, concurrency admission, cancellation/kill switches, audit events, artifact service, redaction, webhook HMAC/signature verification, invite-only registration, tenant deletion/retention.
8. **Rollout and operations:** staged rollout/canary with rollback, kill-switch runbooks and drills, capacity/latency SLOs for cold starts, incident response, and explicit risk-owner acceptance of residual risks.
9. **Verification:** run the acceptance test suite (Section 8) including escape/red-team tests in a staging cluster before any public exposure; commission an independent security review/penetration test; re-run the pre-release audit.

**Fallback rule:** if the sandbox provider is unavailable or policy cannot be enforced, fail the run closed. Never fall back to `UNSANDBOXED` or in-worker/API-side execution.

---

## 7. Deployment Topology Recommendations

### Kubernetes (recommended for hosted multi-tenant)

- Separate namespaces: `control-plane` (API, orchestrator, UI), `data` (PostgreSQL/Redis with NetworkPolicies allowing only control-plane/orchestrator), `sandbox` (tainted node pool, gVisor `RuntimeClass` or Kata/Firecracker), `egress` (proxy, credential broker).
- **Pod Security Standards:** `restricted` (or equivalent) for sandbox pods; `automountServiceAccountToken: false`; no privileged/host namespaces; seccomp `RuntimeDefault`; AppArmor; read-only rootfs; non-root; resource requests/limits; ephemeral-storage limits; topology spread/anti-affinity; PodDisruptionBudgets for control-plane. Enforce admission (Pod Security Admission/OPA/Kyverno) and `ResourceQuota`/`LimitRange` in the sandbox namespace.
- **NetworkPolicies:** default-deny ingress/egress in sandbox namespace; allow DNS only to the policy resolver when required and egress to proxy only; deny all to data/control-plane namespaces, node/kubelet IPs, and metadata ranges. **NetworkPolicy is L3/L4, CNI-dependent, and not reliably FQDN-aware; coverage of node-local/kubelet/ICMP/IPv6 traffic varies.** Cloud firewall/security groups/eBPF-based policy must be the authoritative egress boundary, and tests must cover node IP/kubelet, ClusterIPs, metadata IPv4/IPv6, CGNAT, NAT64, IPv6, and DNS exfiltration. Block IPv6 if not fully controlled.
- **Runtime sandbox:** gVisor `RuntimeClass` (`runsc`) on dedicated nodes; microVM option via Kata Containers with Firecracker or a dedicated microVM orchestrator for plan tiers needing stronger isolation (Firecracker alone is a VMM, not a RuntimeClass). Validate Node.js/native-module compatibility and per-step cold-start cost; prevent sandbox workloads from scheduling on control-plane nodes; node auto-recycling.
- **RBAC:** worker orchestrator RBAC is scoped to create/get/watch/delete sandbox pods and read sandbox status in the sandbox namespace only; no cluster-admin, no secret read across namespaces. Admission control prevents non-sandbox workloads from scheduling on tainted sandbox nodes.
- **Secrets:** external secret store/KMS for control plane with separation of duties and audited break-glass; no long-lived secrets in sandbox namespace; no `AP_ENCRYPTION_KEY` in orchestrator; only short-lived capability tokens via broker; encryption at rest for DB/artifacts; customer-managed keys optional.
- **Cloud identity:** zero cloud workload identity on sandbox pods; image pulls via node/kubelet or orchestrator pre-pull; node IMDS disabled or firewalled; no instance roles reachable from sandboxes.
- **Images:** private registry with digest pinning and admission verification (cosign/SLSA provenance/SBOM policy); no `:latest`; read-only image filesystem in sandbox; image pull secrets only on nodes/service accounts with pull-only rights; SBOM/signing/CVE-response cadence for the sandbox runtime image itself.
- **Observability:** per-tenant/run metrics, egress logs, sandbox lifecycle audit, anomaly alerts; do not log secret values; tenant data retention and deletion policy; operator action auditing.

### Single-host / Compose (private pilot only)

- Compose deployment is **not suitable** for untrusted multi-tenant sandboxes: no strong tenant network isolation, no sandbox runtime by default, shared Docker daemon, limited quota/audit controls.
- Private-pilot posture: continue using hardened Compose (read-only rootfs, cap drop, no-new-privileges, resource limits, internal DB/Redis network) with trusted single organization only; optionally restrict worker egress at host firewall if piece calls are not needed.
- Do not expose Docker socket to app/worker; do not co-locate untrusted workflows with sensitive host data.

---

## 8. Acceptance Tests and Verification Plan (Before Public Launch)

The implementation is not accepted until all of the following pass in staging/production-like infrastructure and are recorded in a release report:

| Area | Test |
|---|---|
| Secret isolation | From Code step and piece sandbox: enumerate env/files/process args/metadata; confirm no DB password, JWT secret, encryption key, cloud credentials, or other tenant tokens; credential only available via broker to allowed destination; no plaintext secrets in scratch/results/artifacts |
| API-side code paths | Enumerate and test piece metadata/action/trigger listings, dynamic prop options, connection tests, OAuth flows, webhook validation, polling triggers, test-step/flow validation, AI/agent tools, and expression evaluation: either executed in sandbox or disabled/denied for untrusted tiers; no piece code executes in trusted API process for untrusted tenants |
| Network isolation | Attempt TCP/UDP to Postgres, Redis, API/ClusterIP, kubelet/node IPs, other sandbox, `169.254.169.254`, IPv6 metadata, arbitrary internet host; all denied except proxy; test full special-use ranges: CGNAT `100.64.0.0/10`/`100.100.100.200`, `0.0.0.0/8`, `192.0.0.0/24`, `198.18.0.0/15`, ULA `fc00::/7`, NAT64 `64:ff9b::/96`, 6to4 `2002::/16`, IPv4-mapped `::ffff:0:0/96`, multicast/reserved; DNS rebinding/redirect/Host/CRLF/domain-fronting SSRF attempts blocked |
| Egress modes | Broker-managed HTTP: host/method/path enforced, origin cert validated, injected auth/cookies stripped on cross-origin redirects, redirects capped, downgrade rejected, sandbox `Authorization`/`Host` overrides rejected. Opaque CONNECT: host:port only, no injection/path policy claimed |
| Egress boundary backstop | With NetworkPolicy alone and with policy removed, verify cloud firewall/security group/eBPF boundary still denies node/kubelet, ClusterIP, metadata, CGNAT/NAT64/IPv6, and DNS exfiltration as designed; document CNI limitations |
| Egress policy | Allowlisted domain succeeds and is logged; non-allowlisted denied; rate/byte limits enforced; Code step offline by default; proxy logs correlate tenant/run/step |
| Sandbox escape | Syscall/fuzz/escape attempts (privileged container escapes, `/proc`/`/sys` abuse, mount, ptrace, bpf, device access, hostPath) fail under gVisor/microVM; no host filesystem/network/process visibility |
| Cross-tenant | Two tenants run concurrently; cannot read/write each other's inputs, outputs, artifacts, logs, cache, env, or tokens; IDOR attempts on API returned 403/404 |
| Resource limits | Fork bomb, memory bomb, CPU loop, tmpfs fill (verify tmpfs accounting against memory limit/OOM), disk-backed emptyDir fill, huge logs/output, many concurrent runs, loop/subflow amplification: sandbox/orchestrator enforces per-run cumulative step/CPU/egress/artifact budget and `activeDeadlineSeconds`; other tenants unaffected; control plane healthy |
| Timeouts/cancellation | Long-running step killed at timeout; user cancel/admin kill stops sandbox within SLA; retries bounded; no orphaned sandbox after orchestrator crash (reaper test) |
| Credential broker | Short-lived token audience/expiry/destination/method binding enforced; sandbox cannot choose destination or policy; broker owns OAuth refresh and refresh tokens never enter sandbox; revoked connection cannot mint token; token cannot access control-plane API or other tenant's connection; proxy injects header without exposing secret to sandbox; redirects strip injected credentials; logs redacted |
| Result channel/artifacts | Forged/out-of-run/malformed/oversized results rejected; log injection/ANSI sanitized; artifact zip bombs/decompression limits and malware scanning/quarantine; per-run audience-bound upload tokens |
| Orchestrator privilege | Orchestrator has no `AP_ENCRYPTION_KEY`/long-lived connection secrets; Kubernetes RBAC scoped to sandbox namespace; admission control blocks non-sandbox workloads on tainted nodes; untrusted flow/expression parsing hardened |
| Supply chain | Package install allowed only via proxy/lockfile; postinstall blocked or sandboxed; tampered digest/package rejected; SBOM/provenance verified for workload and sandbox images; no mutable cache across tenants; scope limited to CE-supported custom pieces/packages |
| Abuse controls | Signup/invite controls, rate limits, mandatory webhook HMAC/provider signature + replay/size limits + quotas, SSRF deny, kill switch, egress anomaly alerting, per-tenant egress identity |
| Cleanup | After success/failure/timeout/cancel/eviction, no sandbox pods/VMs/tmpfs/network objects/tokens remain, node disk/image cache/writable layers reclaimed, audit records complete |
| Failure modes | Proxy down, broker down, orchestrator down, node loss, registry unavailable → fail closed, no unsandboxed/API-side fallback, no secret leak |
| Observability | Dashboards per tenant/run, egress/POLICY denials, sandbox lifecycle, alerts for exceptions/orphans/escape indicators; secrets absent from logs/traces; append-only audit and operator-action logging |
| Cold start/capacity | Image pre-pull/cold-start latency meets SLO; capacity plan accounts for per-step sandbox cost; no warm/reused sandbox pool |
| Independent review | External/independent security review or penetration test of sandbox, proxy, broker, and tenant boundaries; no unresolved high/critical findings before public launch |

---

## 9. Risks, Limitations, and Open Decisions

- **Not implemented:** all controls in this document are design requirements. Current runtime remains unsandboxed; public/multi-tenant use is blocked.
- **Carried-forward release blockers and pre-launch gates:** the Phase 1 audit's release blockers (vulnerability gate, never-executed CI release pipeline, image publication gates) must be tracked to closure in Phase 2 reports and re-verified by a new independent pre-release audit. Sandbox work alone does not clear them. Before public launch, also require: credential/flow migration plan to the broker, staged rollout/canary and rollback plan, kill-switch/runbook drills, latency/capacity SLOs, tenant deletion/retention procedures, and explicit risk-owner acceptance of residual risks.
- **Runtime choice:** gVisor vs microVM trade-off (compatibility/performance vs isolation strength). Recommend gVisor baseline for compatibility with JS engine; evaluate Kata Containers/Firecracker microVM for high-assurance tiers. Validate piece SDK/native module compatibility, syscall coverage, and cold-start cost. gVisor's KVM platform still depends on the host kernel; Firecracker requires a microVM orchestrator/RuntimeClass integration.
- **TLS inspection vs proxy-mediated APIs:** default design avoids MITM/TLS interception; broker-managed HTTP mode uses per-destination/method/path policy + credential injection for HTTP pieces, while opaque CONNECT mode is host:port-only with no injection/path policy. Without interception, HTTPS policy not mediated in mode A is host/port-only and response DLP is impossible. Some legacy pieces may require in-sandbox secrets; document per-piece risk and restrict to verified allowlist.
- **DNS/FQDN enforcement:** depends on proxy being the sole egress path and blocking direct IP egress; validate CNI/cloud firewall rules and IPv6 coverage. NetworkPolicy alone is L3/L4 and CNI-dependent; cloud firewall/security groups/eBPF are the authoritative backstop.
- **Host-root and side channels:** shared hardware side channels are reduced but not eliminated by gVisor; microVM offers stronger boundary. Host-root node compromise can potentially read co-located sandbox memory/in-flight data; dedicated nodes are mandatory, and microVM/confidential computing is required for unqualified tenant-isolation claims. Host/kernel/runtime zero-days remain a residual risk; patch cadence, node isolation, monitoring, and incident response required.
- **Orchestrator trust:** the orchestrator is the most privileged execution component; it must not hold the encryption key or long-lived connection secrets, must have narrow Kubernetes RBAC scoped to the sandbox namespace, and must safely parse untrusted flows/expressions. Residual compromise impact needs explicit blast-radius documentation.
- **API-side piece execution:** not isolated today; the API still runs piece code for metadata/options/connection tests/OAuth/webhook validation/polling triggers/test-step/flow validation. Public launch requires these paths to be sandboxed or disabled for untrusted tiers.
- **Tenant definition and CE package support:** tenants are billing/security boundaries; projects are authorization scopes. Confirm whether the CE build supports user-installed npm packages/custom pieces, and scope supply-chain controls accordingly (bundled pieces + Code-step packages vs custom pieces).
- **Shared egress reputation:** one tenant's abuse can affect shared proxy IPs; per-tier/per-tenant egress identities and documented abuse handling are needed.
- **Upstream dependency coupling:** Activepieces engine/pieces assume worker-local execution and cache access; integration may require upstream-compatible changes/patches and piece compatibility testing. Upgrades must be tracked for security and behavior.
- **Operational cost/complexity:** dedicated sandbox nodes, proxy/broker high availability, observability, and on-call runbooks increase operational burden; per-step sandbox cold-start cost requires capacity planning and cost controls.
- **Abuse prevention is iterative:** allowlists and anomaly detection need tuning; trust tiers/plan limits and legal terms are required for hosted service. Unguessable webhook URLs are not authentication; HMAC/signature validation and replay protection are required.
- **No human security review yet:** this document is a design proposal reviewed by an independent AI agent (see Section 10). A human/independent security firm review and penetration test remain required before public launch.

---

## 10. Independent Review

**Reviewer:** Independent AI agent (separate read-only review session) — **not** a human security assessment.  
**Review date:** 2026-12-29  
**Document reviewed:** Initial draft of this architecture before the revisions below.  
**Verdict:** Sound design foundation — needed revisions before implementation-ready.

### 10.1 High-severity findings and dispositions

1. **Egress proxy model contradictory (CONNECT vs credential injection; redirects and header handling).** *Accepted and fixed.* Section 4.4 now defines two explicit modes: broker-managed HTTP mode (host/method/path policy, credential injection, origin certificate validation, per-hop redirect re-evaluation, auth stripping on cross-origin redirects, redirect cap, downgrade rejection, Host/header/CRLF/SNI/domain-fronting protections) and opaque CONNECT mode (host:port allowlist only, no injection or path policy). It states the host/port-only and no-response-DLP limitations without TLS interception. No direct DNS from sandboxes by default.
2. **Activepieces integration scope too narrow and missed other untrusted code paths.** *Accepted and fixed.* Sections 2, 4.1, 5.2, 6, and 8 now enumerate API-side piece code paths (metadata/action/trigger listings, dynamic prop options, connection tests, OAuth flows, webhook validation, polling triggers, test-step/flow validation, AI/agent tools, expression/formula evaluation) and require them to be sandboxed or disabled for untrusted tiers. Added credential-reference/placeholder and enforced mediated HTTP client requirements. Triggers (hook/poll) and API-side operations are included in the threat model and acceptance tests.
3. **Deny-range and DNS/NetworkPolicy controls incomplete.** *Accepted and fixed.* Sections 4.4, 7, 8, and threats T2/T9/T19 now include the full special-use range set (CGNAT `100.64.0.0/10`/Alibaba `100.100.100.200`, `0.0.0.0/8`, `192.0.0.0/24`, `198.18.0.0/15`, multicast/reserved; IPv6 ULA/link-local/multicast/NAT64/6to4/IPv4-mapped), canonicalization, rejection if any resolved address is non-public, pinned-IP connection, redirect re-checks, blocking DoH/DoT/DNS tunneling, and the requirement that cloud firewall/security groups/eBPF are the authoritative egress boundary because NetworkPolicy is L3/L4 and CNI-dependent. Added explicit node/kubelet/ClusterIP/metadata/CGNAT/NAT64/IPv6/DNS-exfiltration tests.
4. **Resource accounting bugs and missing per-run cumulative budget.** *Accepted and fixed.* Sections 4.6, 4.7, and T5 clarify that tmpfs is memory-backed and must be counted within the memory budget or replaced by disk-backed `emptyDir` with `sizeLimit` under ephemeral-storage limits. Added per-run cumulative budgets (max steps/sandbox launches, CPU-seconds, egress bytes/requests, artifact bytes), pod `activeDeadlineSeconds` backstop, kubelet log rotation/ephemeral-storage accounting, node disk/image-cache cleanup, and image pre-pull/cold-start SLO with reuse forbidden.
5. **Credential/node trust claims overstate achievable isolation.** *Accepted and fixed.* Sections 4.1, 4.3, 4.5, 5.2, and 7 now specify zero cloud workload identity on sandbox pods (image pulls via kubelet/node or orchestrator pre-pull; node IMDS disabled/firewalled), state the host-root node compromise residual and dedicated-node/microVM/confidential-computing requirements, bind broker authority solely to orchestrator dispatch + immutable flow version, have the broker own OAuth refresh (refresh tokens never in sandboxes), bind capability tokens to run/step/attempt/tenant/connection/destination/method, protect against header override/CRLF, require per-tenant envelope encryption and documented proxy/broker blast radius, and require orchestrator secret minimization (no `AP_ENCRYPTION_KEY`), narrow Kubernetes RBAC, admission control, KMS separation, and audited break-glass.
6. **Pre-launch gates incomplete.** *Accepted and fixed.* Sections 6 and 9 carry forward existing release blockers and add credential/flow migration to the broker, staged rollout/canary/rollback, kill-switch/runbook drills, latency/capacity SLOs, tenant deletion/retention, and explicit risk-owner acceptance. This section records the review findings and dispositions.

### 10.2 Medium/low improvements adopted

- Documented upstream execution modes/options (`SANDBOX_CODE_AND_PROCESS`, `NETWORK_MODE`, `SSRF_ALLOW_LIST`, `REUSE_SANDBOX`, `SANDBOX_MEMORY_LIMIT`, `SANDBOX_PROPAGATED_ENV_VARS`) and forbade reuse/warm pools for untrusted tenants (§2, §6).
- Clarified that Firecracker is a VMM requiring Kata Containers or a microVM orchestrator, that gVisor's KVM platform still depends on the host kernel, and that Node.js/native-module compatibility and cold-start cost must be validated (§4.3, §7, §9).
- Defined tenant vs project authorization scope (§3, §5.2, §9).
- Made webhook HMAC/provider signature verification, replay protection, payload caps, and per-flow/tenant quotas mandatory; unguessable URLs are not authentication (§4.9, T11).
- Required admin/plan/trust-tier approval (not tenant self-service) to enable Code-step egress (§4.4).
- Added result-channel/artifact trust requirements (schema validation, sanitization, size caps, audience-bound tokens, forged/out-of-run rejection, zip-bomb limits, malware scanning/quarantine) (§4.6, §4.8, T18, §8).
- Scoped supply-chain claims to confirmed CE capabilities (bundled pieces + Code-step packages; confirm custom/user-installed pieces) and required SBOM/signing/admission/CVE cadence for the sandbox image itself (§4.9, T8, §8).
- Added shared egress reputation/per-tenant egress identity handling (§4.4, §4.9, T19).
- Added append-only/WORM audit, tenant-scoped access, retention/PII limits, and operator-action auditing (§4.8, §4.9).
- Added threat rows T15–T19 and actor rows for insider/operator, compromised orchestrator, API-side piece execution, shared resolver/proxy cache.

### 10.3 Remaining open items

- This remains a design document; **no sandbox implementation exists** and public release is blocked.
- Implementation, acceptance-test execution, a human/independent security firm review and penetration test, and a new independent pre-release audit are still required before public launch.
- Residual risks in Section 9 require explicit risk-owner acceptance and operational readiness (migration, rollback, runbooks, SLOs, capacity) before launch.
