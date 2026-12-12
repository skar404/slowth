# Security policy

Slowth asks for sensitive permissions: Screen Time access, a screen broadcast you start yourself, and website access in Safari. Reports about how it handles them are welcome and taken seriously.

## Reporting a problem

Please report security and privacy problems privately, by email to [denis@malina.page](mailto:denis@malina.page?subject=Slowth%20security%20report). Do not open a public issue for them.

Useful details:

- the Slowth version and build, the platform and its OS version;
- what you observed and why it is a risk;
- steps or a proof of concept that reproduces it;
- whether it is already public anywhere.

Please do not include other people's personal data or screen content in a report.

## What is in scope

- screen frames, app selections, browsing data or settings leaving the device, or being stored when they should not be;
- a website or another app influencing Slowth's blocking, pauses or Strict mode in a way the user did not choose;
- the downloadable blocking rules being used for anything other than their documented purpose;
- weaknesses in release signing, checksums or provenance described in [docs/BUILD_TRUST.md](docs/BUILD_TRUST.md).

Getting around your own restrictions on your own device is not a vulnerability. Strict mode is a voluntary commitment tool, not tamper-proof parental control.

## Supported versions

Fixes are made on `main` and shipped in the next release. Please check the [latest release](https://github.com/skar404/slowth/releases/latest) or the current App Store version before reporting.

Slowth is maintained by one person in their own time, so there is no guaranteed response time and no bug bounty. Reports are read, and reporters are credited if they want to be.
