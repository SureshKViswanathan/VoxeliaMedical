# Security Policy

## Reporting a vulnerability

Do not open a public issue for an exploitable vulnerability. Use the
repository's private security-advisory channel when it is available. Until a
repository-specific contact is configured, use Raster Images' established
private security channel.

Include only sanitised information necessary to reproduce the problem:

- the affected commit or version;
- the affected Apple platform and ARM64 device class;
- minimal reproduction steps using synthetic semantics or data;
- potential confidentiality, integrity, availability, semantic-correctness,
  concurrency or memory-safety impact; and
- a proposed mitigation, when known.

Never include credentials, private keys, patient-derived data, private dataset
identifiers, local dataset paths, production logs or unsanitised diagnostics.
The prohibitions in [`PRIVACY.md`](PRIVACY.md) apply to reports and attachments.

## Supported state

The current source contains the PH-10 application-neutral medical-semantics
implementation and the PH-12 anatomical-orientation extension. No tagged
release or clinical-use claim is authorised. Security reports must identify
the exact affected commit; supported release versions and disclosure timelines
will be stated when a release is authorised.

## Coordinated disclosure

The project will validate a private report, assess affected revisions,
coordinate a correction and publish an advisory only when users can reasonably
remediate the issue. A vulnerability report does not authorise disclosure of
patient-derived or confidential material.
