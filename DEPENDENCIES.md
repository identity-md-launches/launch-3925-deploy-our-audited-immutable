# Vendored dependencies

All required Solidity files are ordinary repository files; no submodules or package-manager state are required for an offline build.

| Dependency | Upstream revision | Delivered subset | License |
| --- | --- | --- | --- |
| OpenZeppelin Contracts 5.1.0 | `69c8def5f222ff96f2b5beff05dfba996368aa79` | ERC-721, interfaces, ReentrancyGuard, Base64, Strings and transitive utility imports | MIT, `lib/openzeppelin-contracts/LICENSE` |
| forge-std 1.9.7 | `77041d2ce690e692d6e03cc812b57d1ddaa4d505` | `src/` test/script helpers | MIT / Apache-2.0, `lib/forge-std/LICENSE-MIT`, `lib/forge-std/LICENSE-APACHE` |

Upstreams: https://github.com/OpenZeppelin/openzeppelin-contracts and https://github.com/foundry-rs/forge-std.

Vendored source contents are unmodified. Unused OpenZeppelin source files were omitted. Application libraries are internal and produce no external link placeholders.
