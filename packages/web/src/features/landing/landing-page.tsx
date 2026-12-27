import {
  ArrowRight,
  Check,
  CheckCircle2,
  Database,
  FileText,
  Github,
  Globe,
  HardDrive,
  History,
  Lock,
  Mail,
  RotateCcw,
  Server,
  ShieldCheck,
  Table2,
  Terminal,
  UserCheck,
  Workflow,
} from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import { Link } from 'react-router-dom';

import { BRAND } from '@/lib/brand';

import './landing.css';

const CLONE_URL = `${BRAND.repoUrl}.git`;

const LOCAL_COMMANDS = `git clone ${CLONE_URL}
cd UMBA-Workflow
git checkout feature/umba-workflow-rebrand
cp .env.example .env

# Generate the secrets and paste them into .env:
openssl rand -hex 16   # AP_ENCRYPTION_KEY
openssl rand -hex 32   # AP_JWT_SECRET

# Also set AP_POSTGRES_PASSWORD in .env, then start:
docker compose up -d --build`;

const VPS_COMMANDS = `git clone ${CLONE_URL}
cd UMBA-Workflow
git checkout feature/umba-workflow-rebrand
cp .env.example .env

# Set AP_FRONTEND_URL=https://workflow.umbaconsulting.com
# and the database password / secrets described in .env.example
docker compose up -d --build`;

const CADDY_FILE = `workflow.umbaconsulting.com {
    reverse_proxy 127.0.0.1:8080
}`;

type Step = {
  number: string;
  kind: string;
  title: string;
  detail: string;
  icon: LucideIcon;
};

const REIMBURSEMENT_STEPS: Step[] = [
  {
    number: '01',
    kind: 'Trigger',
    title: 'Form submission',
    detail:
      'An employee submits a reimbursement request through a hosted form.',
    icon: FileText,
  },
  {
    number: '02',
    kind: 'Action',
    title: 'Structured record',
    detail:
      'The request is saved as a structured record, for example in a table.',
    icon: Database,
  },
  {
    number: '03',
    kind: 'Human in the loop',
    title: 'Human approval',
    detail:
      'A manager reviews the request and approves or rejects it before anything else happens.',
    icon: UserCheck,
  },
  {
    number: '04',
    kind: 'Action',
    title: 'Email',
    detail: 'The employee receives an email with the decision.',
    icon: Mail,
  },
];

type Capability = {
  title: string;
  description: string;
  icon: LucideIcon;
};

const CAPABILITIES: Capability[] = [
  {
    title: 'Visual workflow editor',
    description:
      'Build workflows step by step on a visual canvas: add a trigger, chain actions, and configure each step in a form.',
    icon: Workflow,
  },
  {
    title: 'Forms, webhooks and schedules',
    description:
      'Start a run from a hosted form, an incoming webhook, a schedule, or manually from the editor.',
    icon: FileText,
  },
  {
    title: 'Human approval steps',
    description:
      'Pause a run and wait for a person to approve or reject before the workflow continues.',
    icon: ShieldCheck,
  },
  {
    title: 'Tables and structured data',
    description:
      'Store and look up records such as requests, reference lists or status tracking in built-in tables.',
    icon: Table2,
  },
  {
    title: 'Run history',
    description:
      'Inspect runs, step inputs and outputs, and retry a failed step when something needs attention.',
    icon: History,
  },
  {
    title: 'Email, HTTP and built-in pieces',
    description:
      'Send email over SMTP, call other systems with HTTP steps, and use the built-in pieces included with the Community Edition.',
    icon: Mail,
  },
];

export function LandingPage() {
  return (
    <div className="umba-landing" id="top">
      <a className="ul-skip-link" href="#main-content">
        Skip to content
      </a>

      <header className="ul-header">
        <div className="ul-container ul-header-inner">
          <a className="ul-brand" href="#top" aria-label="UMBA Workflow home">
            <img
              className="ul-brand-mark ul-brand-mark-light"
              src={BRAND.logos.light}
              alt=""
              width={36}
              height={36}
            />
            <img
              className="ul-brand-mark ul-brand-mark-dark"
              src={BRAND.logos.dark}
              alt=""
              width={36}
              height={36}
            />
            <span className="ul-brand-word">
              UMBA <span>Workflow</span>
            </span>
          </a>

          <nav className="ul-nav" aria-label="Main">
            <a href="#example">Example</a>
            <a href="#capabilities">Capabilities</a>
            <a href="#get-started">Get started</a>
          </nav>

          <div className="ul-header-actions">
            <Link to="/flows" className="ul-btn ul-btn-primary ul-btn-sm">
              Open Workflow
              <ArrowRight aria-hidden="true" />
            </Link>
          </div>
        </div>

        <nav className="ul-mobile-nav" aria-label="Sections">
          <a href="#example">Example</a>
          <a href="#capabilities">Capabilities</a>
          <a href="#get-started">Get started</a>
        </nav>
      </header>

      <main id="main-content">
        <section className="ul-hero" aria-labelledby="ul-hero-title">
          <div className="ul-container ul-hero-grid">
            <div className="ul-hero-copy">
              <p className="ul-eyebrow">
                <span className="ul-eyebrow-dot" aria-hidden="true" />
                By {BRAND.companyName}
              </p>
              <h1 id="ul-hero-title" className="ul-hero-title">
                UMBA <span>Workflow</span>
              </h1>
              <p className="ul-hero-lead">
                Build and automate office workflows with a visual editor.
              </p>
              <div className="ul-cta-row">
                <Link
                  to="/flows"
                  className="ul-btn ul-btn-primary ul-btn-lg"
                  data-testid="landing-open-workflow"
                >
                  Open Workflow
                  <ArrowRight aria-hidden="true" />
                </Link>
                <a
                  href="#run-locally"
                  className="ul-btn ul-btn-secondary ul-btn-lg"
                  data-testid="landing-run-locally"
                >
                  <Terminal aria-hidden="true" />
                  Run locally
                </a>
              </div>
              <ul className="ul-hero-points" aria-label="Highlights">
                <li>
                  <Check aria-hidden="true" /> Self-hosted on your own server
                </li>
                <li>
                  <Check aria-hidden="true" /> No credit card or cloud account
                </li>
                <li>
                  <Check aria-hidden="true" /> Open-source core
                </li>
              </ul>
            </div>

            <div className="ul-hero-visual">
              <div
                className="ul-canvas"
                role="img"
                aria-label="Illustrative example of a reimbursement workflow with four steps: form submission, structured record, human approval and email. This is an example, not a live demo."
              >
                <div className="ul-canvas-bar" aria-hidden="true">
                  <span className="ul-window-dots">
                    <i />
                    <i />
                    <i />
                  </span>
                  <span className="ul-canvas-title">
                    UMBA Workflow — example canvas
                  </span>
                  <span className="ul-chip-example">Example</span>
                </div>
                <div className="ul-canvas-body" aria-hidden="true">
                  <div className="ul-canvas-grid">
                    {REIMBURSEMENT_STEPS.map((step, index) => {
                      const Icon = step.icon;
                      return (
                        <div className="ul-canvas-step-wrap" key={step.title}>
                          <div className="ul-canvas-step">
                            <span className="ul-node-icon">
                              <Icon />
                            </span>
                            <span className="ul-node-text">
                              <span className="ul-node-kind">
                                {step.number} · {step.kind}
                              </span>
                              <span className="ul-node-title">
                                {step.title}
                              </span>
                            </span>
                            <span className="ul-node-status">
                              <CheckCircle2 />
                            </span>
                          </div>
                          {index < REIMBURSEMENT_STEPS.length - 1 && (
                            <span className="ul-canvas-connector" />
                          )}
                        </div>
                      );
                    })}
                  </div>
                </div>
              </div>
              <p className="ul-canvas-caption">
                <span className="ul-chip-example ul-chip-inline">
                  Example
                </span>
                Illustrative reimbursement workflow — not a live demo.
              </p>
            </div>
          </div>
        </section>

        <section
          id="example"
          className="ul-section"
          aria-labelledby="ul-example-title"
        >
          <div className="ul-container">
            <div className="ul-section-head">
              <p className="ul-eyebrow">Example workflow</p>
              <h2 id="ul-example-title" className="ul-section-title">
                A reimbursement workflow, start to finish
              </h2>
              <p className="ul-section-lead">
                Here is one office process you can build in the visual editor:
                a form submission becomes a structured record, waits for human
                approval, and ends with an email.
              </p>
            </div>

            <ol className="ul-flow-grid">
              {REIMBURSEMENT_STEPS.map((step, index) => {
                const Icon = step.icon;
                return (
                  <li className="ul-flow-card" key={step.title}>
                    <div className="ul-flow-card-top">
                      <span className="ul-flow-number">{step.number}</span>
                      <span className="ul-flow-icon">
                        <Icon aria-hidden="true" />
                      </span>
                    </div>
                    <span className="ul-flow-kind">{step.kind}</span>
                    <h3>{step.title}</h3>
                    <p>{step.detail}</p>
                    {index < REIMBURSEMENT_STEPS.length - 1 && (
                      <span className="ul-flow-arrow" aria-hidden="true">
                        <ArrowRight />
                      </span>
                    )}
                  </li>
                );
              })}
            </ol>

            <p className="ul-disclaimer" role="note">
              <strong>Illustrative example.</strong> This diagram shows what a
              workflow could look like; it is not a live demo or a preinstalled
              template. You build the actual steps yourself inside UMBA
              Workflow.
            </p>
          </div>
        </section>

        <section
          id="capabilities"
          className="ul-section ul-section-alt"
          aria-labelledby="ul-capabilities-title"
        >
          <div className="ul-container">
            <div className="ul-section-head">
              <p className="ul-eyebrow">What you can do</p>
              <h2 id="ul-capabilities-title" className="ul-section-title">
                Practical automation for everyday office work
              </h2>
              <p className="ul-section-lead">
                The Community Edition includes the visual builder, triggers,
                actions and data tools you need to automate recurring
                processes.
              </p>
            </div>

            <div className="ul-capabilities-grid">
              {CAPABILITIES.map((capability) => {
                const Icon = capability.icon;
                return (
                  <article className="ul-capability-card" key={capability.title}>
                    <span className="ul-capability-icon">
                      <Icon aria-hidden="true" />
                    </span>
                    <h3>{capability.title}</h3>
                    <p>{capability.description}</p>
                  </article>
                );
              })}
            </div>

            <p className="ul-edition-note">
              <Lock aria-hidden="true" />
              <span>
                UMBA Workflow is built on the open-source Activepieces
                Community Edition (v0.95.0). Enterprise-only features such as
                SSO, embedded portals and platform-managed SMTP are not enabled
                in this default setup.
              </span>
            </p>
          </div>
        </section>

        <section
          id="get-started"
          className="ul-section ul-section-alt"
          aria-labelledby="ul-started-title"
        >
          <div className="ul-container">
            <div className="ul-section-head">
              <p className="ul-eyebrow">Get started</p>
              <h2 id="ul-started-title" className="ul-section-title">
                Run it locally or host it on your own VPS
              </h2>
              <p className="ul-section-lead">
                UMBA Workflow is self-hosted software. Everything is in the{' '}
                <a
                  href={BRAND.repoUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  GitHub repository
                </a>
                : the rebranded web app, Docker configuration, scripts and
                documentation.
              </p>
            </div>

            <div className="ul-started-grid">
              <article
                id="run-locally"
                className="ul-start-card"
                aria-labelledby="ul-local-title"
              >
                <div className="ul-start-card-head">
                  <span className="ul-start-icon">
                    <Terminal aria-hidden="true" />
                  </span>
                  <div>
                    <h3 id="ul-local-title">Run locally with Docker Compose</h3>
                    <p>Try it on your own machine in a few minutes.</p>
                  </div>
                </div>

                <h4>Prerequisites</h4>
                <ul className="ul-check-list">
                  <li>
                    <Check aria-hidden="true" /> Docker Desktop, or Docker
                    Engine with Docker Compose v2
                  </li>
                  <li>
                    <Check aria-hidden="true" /> Git
                  </li>
                  <li>
                    <Check aria-hidden="true" /> Around 4 GB of free memory for
                    the containers
                  </li>
                </ul>

                <h4>Start it</h4>
                <CodeBlock label="Terminal">{LOCAL_COMMANDS}</CodeBlock>

                <h4>Open it</h4>
                <p>
                  Go to{' '}
                  <a href="http://localhost:8080">http://localhost:8080</a>.
                  The first account you create becomes the workspace owner.
                </p>

                <h4>Stop or reset</h4>
                <ul className="ul-check-list ul-plain-list">
                  <li>
                    <code>docker compose down</code> stops the containers and
                    keeps your data in named volumes.
                  </li>
                  <li>
                    <code>docker compose down -v</code> also deletes the data
                    volumes for a clean start.
                  </li>
                </ul>
              </article>

              <article
                className="ul-start-card"
                aria-labelledby="ul-vps-title"
              >
                <div className="ul-start-card-head">
                  <span className="ul-start-icon">
                    <Server aria-hidden="true" />
                  </span>
                  <div>
                    <h3 id="ul-vps-title">Self-host on a Linux VPS</h3>
                    <p>
                      Put it online at{' '}
                      <strong>workflow.umbaconsulting.com</strong> or your own
                      domain.
                    </p>
                  </div>
                </div>

                <h4>Before you start</h4>
                <ul className="ul-check-list">
                  <li>
                    <Check aria-hidden="true" /> A Linux VPS with Docker Engine
                    and Compose v2, and a domain pointed at it
                  </li>
                  <li>
                    <Check aria-hidden="true" /> Ports 80 and 443 open for
                    HTTPS
                  </li>
                </ul>

                <h4>Configure and start</h4>
                <CodeBlock label="VPS terminal">{VPS_COMMANDS}</CodeBlock>

                <h4>Required values in .env</h4>
                <ul className="ul-check-list">
                  <li>
                    <Check aria-hidden="true" />{' '}
                    <code>AP_FRONTEND_URL</code> — your public HTTPS URL, used
                    for redirects, OAuth callbacks, form links and webhook URLs
                  </li>
                  <li>
                    <Check aria-hidden="true" />{' '}
                    <code>AP_POSTGRES_PASSWORD</code> — a strong database
                    password
                  </li>
                  <li>
                    <Check aria-hidden="true" />{' '}
                    <code>AP_ENCRYPTION_KEY</code> — 32 hex characters from{' '}
                    <code>openssl rand -hex 16</code>
                  </li>
                  <li>
                    <Check aria-hidden="true" /> <code>AP_JWT_SECRET</code> —
                    from <code>openssl rand -hex 32</code>
                  </li>
                </ul>

                <h4>Put HTTPS in front</h4>
                <p>
                  The app listens on <code>127.0.0.1:8080</code> only. Use a
                  reverse proxy such as Caddy to serve HTTPS with automatic
                  certificates:
                </p>
                <CodeBlock label="/etc/caddy/Caddyfile">{CADDY_FILE}</CodeBlock>

                <div className="ul-vps-notes">
                  <p>
                    <HardDrive aria-hidden="true" />
                    <span>
                      <strong>Persistent storage.</strong> PostgreSQL, Redis and
                      the app cache live in named Docker volumes, so containers
                      can be recreated without losing workflows or
                      connections.
                    </span>
                  </p>
                  <p>
                    <RotateCcw aria-hidden="true" />
                    <span>
                      <strong>Backups.</strong> Run{' '}
                      <code>./scripts/backup.sh</code> on a schedule and copy
                      the archives off the server. See{' '}
                      <code>docs/DEPLOYMENT.md</code> for restore steps.
                    </span>
                  </p>
                </div>
              </article>
            </div>

            <div className="ul-started-footer">
              <a
                className="ul-btn ul-btn-ghost ul-btn-lg"
                href={BRAND.repoUrl}
                target="_blank"
                rel="noopener noreferrer"
              >
                <Github aria-hidden="true" />
                View the repository
              </a>
              <a
                className="ul-btn ul-btn-ghost ul-btn-lg"
                href={BRAND.companyUrl}
                target="_blank"
                rel="noopener noreferrer"
              >
                <Globe aria-hidden="true" />
                umbaconsulting.com
              </a>
            </div>
          </div>
        </section>

        <section className="ul-cta-band" aria-labelledby="ul-cta-title">
          <div className="ul-container ul-cta-band-inner">
            <div>
              <h2 id="ul-cta-title">Ready to map your first office process?</h2>
              <p>
                Open the workflow editor and start with the reimbursement
                example above.
              </p>
            </div>
            <Link to="/flows" className="ul-btn ul-btn-light ul-btn-lg">
              Open Workflow
              <ArrowRight aria-hidden="true" />
            </Link>
          </div>
        </section>
      </main>

      <footer className="ul-footer">
        <div className="ul-container ul-footer-grid">
          <div className="ul-footer-brand">
            <a className="ul-brand" href="#top" aria-label="Back to top">
              <img
                className="ul-brand-mark ul-brand-mark-light"
                src={BRAND.logos.light}
                alt=""
                width={32}
                height={32}
              />
              <img
                className="ul-brand-mark ul-brand-mark-dark"
                src={BRAND.logos.dark}
                alt=""
                width={32}
                height={32}
              />
              <span className="ul-brand-word">
                UMBA <span>Workflow</span>
              </span>
            </a>
            <p>
              Build and automate office workflows with a visual editor. A{' '}
              {BRAND.companyName} project.
            </p>
          </div>

          <nav className="ul-footer-links" aria-label="Footer">
            <a
              href={BRAND.companyUrl}
              target="_blank"
              rel="noopener noreferrer"
            >
              {BRAND.companyName}
            </a>
            <a
              href={BRAND.repoUrl}
              target="_blank"
              rel="noopener noreferrer"
            >
              GitHub repository
            </a>
            <a
              href={BRAND.upstreamUrl}
              target="_blank"
              rel="noopener noreferrer"
            >
              Built on Activepieces
            </a>
          </nav>
        </div>
        <div className="ul-container ul-footer-legal">
          <p>
            © {new Date().getFullYear()} {BRAND.companyName}. UMBA Workflow is
            based on Activepieces open-source software, licensed under the MIT
            License; Activepieces is developed by Activepieces Inc.
          </p>
        </div>
      </footer>
    </div>
  );
}

function CodeBlock({
  label,
  children,
}: {
  label: string;
  children: string;
}) {
  return (
    <div className="ul-code">
      <div className="ul-code-label">{label}</div>
      <pre tabIndex={0} aria-label={`${label} commands`}>
        <code>{children}</code>
      </pre>
    </div>
  );
}
