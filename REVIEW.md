# Mainnet promotion review

This is the implementing contributor's verification record, not an independent security audit. It supersedes the upstream Sepolia execution record. The mainnet delta must receive independent contributor review before release. No deployment transaction was sent.

## Changes reviewed

The production diff from commit `9564be79adf5e28b8b50e4e5de187158dba4a7da` is limited to the binding Ethereum parent address, royalties always payable to treasury, and polygonal cell geometry. See [docs/PROMOTION.md](docs/PROMOTION.md). The constructor remains nonpayable with zero arguments and no external calls. `TextBuffer`, vendored dependencies, compiler settings, and the local-only deployment script are unchanged from the pinned archive.

## Executed verification

With Forge 1.9.0 and the pinned Solidity 0.8.26 compiler:

- `forge build --sizes` passed. Application runtime: **17,881 bytes**; creation code: **18,789 bytes**. Both are below EIP-170/EIP-3860 bounds; link references are empty. The constructor ABI has no inputs and is nonpayable. [Build evidence](docs/build-evidence.json) records the source and creation-code hashes.
- `FOUNDRY_FUZZ_SEED=0xd4e8d1fdefbc34ad5622ae0164c90f7cb627ed7b5fcdf9cb249804acd1660430 forge test -vv` passed: **74 passed, 0 failed, 1 expected mainnet integration setup skip**, across 13 suites. Fourteen fuzz tests each completed 512 accepted runs. The full 10,000-mint sellout test passed; aggregate test gas is paused only for that sequence, not individual mint/view gas tests.
- The ownership/data/conservation invariant group completed **128 × 64 = 8,192 calls**. The payout/refusal/forced-ETH group completed **96 × 64 = 6,144 calls**. All six invariant conditions passed, with **14,336 total calls and zero unexpected handler reverts**.
- `MainnetIntegrationTest`, run separately on chain 1 at block **26,716,496** with `--no-storage-caching`, passed **5/5**. No mocked parent or code replacement is used by this suite. The live parent has 20,962 runtime bytes and the runtime hash recorded in [mainnet-baseline.json](docs/mainnet-baseline.json).
- The targeted `--gas-report` run passed **3/3**: mint/withdraw events and both maximum metadata tests. The maximum-length eight-slice URI measured **1,804,341 gas**; the explicitly cooled call including call/response overhead measured **1,804,346 gas**. Both capped static calls succeeded below **16,770,000 gas**. The maximum fixture URI was **15,978 bytes**, below its 32,768-byte buffer.
- `forge fmt --check` passed. All 51 vendored dependency files were compared byte-for-byte with the pinned archive and matched.

The protected floor was read as an acceptance input. Its later manifest-driven factory rehearsal has not been claimed as executed here; the repository's deployment tests independently rehearse the constructor, runtime and privilege restrictions without environment variables. These local results are evidence for review, not independent authority.

## Coverage

| Behavior | Evidence |
| --- | --- |
| Fixed chain-1 wiring, empty-chain factory constructor, no factory privilege, code-size and opcode restrictions | `test/Deployment.t.sol` |
| Standalone/linked mint, parent owner snapshots, exact fee, aliases and transfers | `test/PlaneLyricCellNFT.t.sol`, `test/Payments.t.sol` |
| Actual mainnet parent runtime, live owner/creator calls, parent transfer, refusing recipient and treasury alias | `test/MainnetIntegration.t.sol`, [mainnet observation](docs/mainnet-baseline.json) |
| Every input bound, unsafe ASCII, CID alphabet, parent failures and malformed return data | `test/Validation.t.sol`, `test/AdversarialEdges.t.sol` |
| Canonical typed ABI identity, calldata relocation/padding/aliasing and duplicate refusal | `test/CanonicalEncoding.t.sol` |
| Complete mint rollback, reentrant mint/withdraw, smart-wallet forwarding and rejection | `test/Receivers.t.sol` |
| Exact 200-bps treasury royalty before/after transfers, unknown IDs, maximum sale price | `test/PlaneLyricCellNFT.t.sol`, `test/AdversarialEdges.t.sol`, `test/Receivers.t.sol` |
| Parsed JSON round trips, deterministic polygons, safe XML, maximum buffers and cold view-gas ceiling | `test/Metadata.t.sol` |
| Event accounting, insufficient gas, estimated-wallet-gas equivalence | `test/GasAndEvents.t.sol`, `test/WalletGasLyric.t.sol` |
| Every edition through 10,000 and rejection of edition 10,001 | `test/Payments.t.sol` |
| Per-payee liabilities, withdrawals, aliases, forced ETH, refusals, ownership, deduplication and immutable data | Both suites in `test/invariant/` |

Unit doubles from the pinned suite live only under `test/` to exercise adversarial dependency responses. They do not appear in the application or deployment script. The separately executed mainnet integration suite verifies real code at the specified address and does not replace code or mock calls. It creates its test parent only in the local fork because live supply was zero at the pinned block.

## Manual analysis

- `mintLyricCell` requires exactly 0.005 ETH. It validates bounded data and duplicate status before writes. Nonzero parents require successful, nonzero `ownerOf` and `creatorOf` results through static calls. Standalone minting makes no parent query.
- Supply, scaffold identity/data, creator, and every payment effect are complete before the safe-mint receiver hook. The shared reentrancy guard protects mint and withdrawal. Transfer during a receiver hook is permitted and cannot move previous credits or alter the treasury royalty.
- Credits accumulate with addition, preserving holder/creator/treasury aliases. Linked allocations are 0.0035 / 0.00075 / 0.00075 ETH. The treasury receives the subtraction remainder. Cumulative mint fees are bounded by 50 ETH.
- `withdraw` only spends the caller's credit, clears liability before calling the payee, and reverts atomically on refusal. One refusing payee cannot block other recipients. There is no mint-time ETH push.
- Royalties divide `salePrice` by 50, avoiding overflow across the full uint256 range. The recipient is treasury regardless of token existence, creator, or current owner. Royalty queries do not accrue mint-fee credits; marketplace royalties are advisory ERC-2981 payments.
- Hashing uses typed `abi.encode`, independent of calldata layout. There is no packed encoding of adjacent dynamic fields. Identical scaffold data cannot be reminted with another caller or parent.
- Safe ASCII excludes JSON/XML structure characters. JSON escapes URI delimiters `#`, `%`, `?`; SVG escapes ampersands. User text is only inserted as text. SVG has fixed geometry, no scripts, external loads or user-selected URLs.
- The metadata renderer reads the stored scaffold once. Each fragment is appended once into bounded buffers. All loops are bounded by validated string/slice sizes or the fixed 16-cell grid. Memory copies stay within allocated capacity; finalization happens after appends.
- No owner, setter, privileged mint, burn, pause, initializer, upgrade, rescue, proxy, fungible token or pool is present. Internal libraries produce no external link references.

Forge lint warnings concern deliberate integer row indexing, bounds-check reverts inside bounded loops, Solidity zero-initialized accumulators / payees assigned by successful calls, and the guarded ETH withdrawal call. They do not establish an exploitable defect. No warning suppression was added. Slither, Mythril and an external independent audit were not run by this worker.

## Trust assumptions and operations

The immutable parent must preserve its ownership/creator ABI and semantics. Its failures can stop future linked mints; they cannot stop standalone mints or existing withdrawals. Runtime hash observation and successful fork execution are not explorer-source verification.

Scaffold identity is exact typed data, not semantic or musical identity. A disclosed scaffold is first-come and can be front-run; there is no authorship attestation. The schema projection does not prove external CID availability, licensing, or omitted media content.

Parent transfers affect future mint allocations only. Recipients must initiate their own withdrawals and be able to receive ETH. Forced ETH and accidentally transferred assets have no rescue path. No admin can repair a mistake after launch. These are intentional immutable-contract responsibilities, documented in [README.md](README.md) and [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md).

The launch service must perform independent review, final manifest/factory simulation, chain-1 deployment, confirmed receipt publication, and explorer verification with the pinned compiler settings. This worker has neither claimed a deployed address nor authored a manifest.
