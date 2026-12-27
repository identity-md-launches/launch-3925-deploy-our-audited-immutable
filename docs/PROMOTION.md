# Mainnet promotion and provenance

The starting source is the requester-pinned [PlaneLyricCellNFT repository commit](https://github.com/identity-md-launches/launch-3921-build-test-independently-review/tree/9564be79adf5e28b8b50e4e5de187158dba4a7da), retrieved as an archive at that exact revision. The source is not promoted byte-for-byte: three binding mainnet requirements differ from it. Its previously reported Sepolia audit and test totals do not certify these changes.

| Application file | Mainnet change | Reason |
| --- | --- | --- |
| `src/PlaneLyricCellNFT.sol` | Immutable `soundNFT` becomes `0x7e84608894f8e5138611166845c68C63F5d9B6f5` | Binding chain-1 parent; old source targeted Sepolia |
| `src/PlaneLyricCellNFT.sol` | `royaltyInfo` always returns treasury with `salePrice / 50` | Brief requires all 200-bps secondary royalties to treasury; old source paid the minter |
| `src/LyricMetadata.sol` | Each cell uses a fixed six-vertex polygon | Brief requires polygonal cells; old source drew circles |
| `src/TextBuffer.sol` | No change | Preserve bounded single-pass rendering |

Fee, payout split, supply, storage tuple, typed scaffold hash, validation, ERC-721 behavior, reentrancy protection, and pull withdrawals retain the pinned implementation. No constructor arguments, external constructor calls, initializer, admin, proxy, pause, fungible token or pool were added. Dependencies and compiler settings retain their pinned source versions.

Tests were carried forward with the mainnet address and treasury royalty expectations. Mainnet integration replaces the old Sepolia fork suite, verifying the live runtime and exercising its real mint/transfer/creator ABI without substitutions. Additional regression checks cover fixed polygon geometry, treasury royalties after transfers and callback forwarding, and cold-storage maximum metadata gas. Offline adversarial doubles remain test scaffolding only; the deployed application has exactly the literal mainnet dependency.

`docs/upstream-sha256.json` records the archive SHA-256 and original application/configuration hashes so a reviewer can reproduce the small source delta. All dependencies are ordinary files under `lib/`, with licenses and exact revisions in `DEPENDENCIES.md`. No installation or external fetch is needed by `forge build` or the default test suite.

## Reference scaffold interpretation

The [reference JSON](https://pds.ein.place/drop/explore/einvideos/lyric-cells/scaffold.json) was inspected as schema data. Its observed SHA-256 was `6f9043efbb4840b9861b2c33e8f6c7246215c12973b13e71887b7578ad5ee40d` (7,790 bytes). It declares `ein-output-scaffold/1` and contains four slices, each with timing, cells, events and presentation metadata. The URL was not content-pinned by the requester; this digest records an observation, not an authenticity claim.

As in the pinned implementation, the contract commits `keccak256(abi.encode(LyricCellInput))`, a bounded typed projection. It does not claim to hash raw reference JSON bytes or verify external CID contents. Frame and sample rates are fixed at 27 and 54,000. Full geometry, event payloads, audio, video, and source media are not stored or recreated. No fetched media is needed to mint or render metadata. Test text and the fork's one-degree exercise are synthetic test inputs.

## Launch boundary

This repository prepares one immutable application for the IdentityMD launch service. No worker transaction was signed or broadcast. No manifest, deployment address, or receipt is invented. The service must independently review the changed source, produce its manifest, simulate and deploy on chain 1, record the confirmed receipt, and verify source with the pinned compiler settings. Operational details are in `docs/DEPLOYMENT.md`.
