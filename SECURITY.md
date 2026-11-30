# Security Policy

## Supported Branches

Security fixes are applied to the default active development branch:

| Branch | Supported |
|--------|-----------|
| `Vodka_Stable` | Yes |
| `unstable` | Yes |
| Legacy upstream branches | No |

## Reporting a Vulnerability

Please **do not** disclose security vulnerabilities in public GitHub issues or pull requests.

Instead, report vulnerabilities privately through **GitHub Security Advisories** on the `buntatoes/vodka` repository (`Security` -> `Advisories` -> `Report a vulnerability`).

When submitting a report, please include:
- Affected component (e.g., `vodka-preloader`, `vodka-loader`, `vodkaserver`, `vodka-wayland`, `vodka-install`)
- Architecture and Linux kernel version
- Minimal reproduction steps or proof-of-concept
- Potential impact (e.g., local privilege escalation, symlink race, memory corruption, arbitrary file write)

## Security Architecture Focus Areas

Vodka treats the following boundaries as security-critical:
- **`vodka-preloader`**: Freestanding ELF parsing, segment alignment/bounds checks, `VODKAPRELOADRESERVE` range validation, and clean register/stack handoff to `ld-linux`.
- **`vodkaserver`**: Prefix directory ownership (`getuid()`), strict `0700`/`0600` permissions on `/tmp/.vodka-<uid>/server-*`, `lock`, and `socket`, handle access-right checks, and bounded 64-byte IPC wire framing.
- **`vodka-wayland`**: Wayland binary wire message length/alignment bounds checking, `SCM_RIGHTS` descriptor handling, and `memfd_create` buffer sizing.
- **`vodka-install`**: Atomic staging directory creation (`0700`) and `O_CREAT | O_EXCL` file writes.
