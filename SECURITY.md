# Security Policy

## Supported Versions

Only the latest release is actively supported with security updates.

| Version | Supported          |
| ------- | ------------------ |
| latest  | :white_check_mark: |
| < latest | :x:              |

## Reporting a Vulnerability

**Please do NOT report security vulnerabilities through public GitHub issues.**

Instead, send an email to **cupsoda@gmail.com** with:

- A clear description of the vulnerability
- Steps to reproduce (proof-of-concept code or a screencast helps)
- The affected version(s)
- Any potential mitigations you've identified

We aim to:

- **Acknowledge** your report within 48 hours
- Provide an initial **assessment** within 5 business days
- Keep you informed of our progress toward a fix
- Credit you in the release notes (unless you prefer to remain anonymous)

## Scope

Security issues that qualify include:

- Privilege escalation (escaping the app's intended sandbox/permission boundaries)
- Unauthorized access to clipboard data or snippet contents
- Injection vectors through snippet content or URL handling
- Weaknesses in the license verification flow that allow bypassing activation

## Out of Scope

- Issues that require unrestricted physical access to the machine
- Social-engineering attacks
- Vulnerabilities in third-party dependencies that have already been publicly disclosed (please report those upstream)

## Process

1. We'll confirm receipt and open a private fork to investigate.
2. Once a fix is ready, we'll coordinate a disclosure timeline with you.
3. A security advisory will be published on GitHub, crediting you as the reporter (if desired).

Thank you for helping keep OmniSwitch and its users safe.
