# Plane Sound Lyric Cells

`src/PlaneLyricCellNFT.sol` is a contracts-only, immutable ERC-721 collection with ERC-2981 royalties and ERC-4906 interface support. It stores a bounded projection of `ein-output-scaffold/1`, and renders its own JSON and deterministic 4×4 polygonal SVG graph. There is no ERC-20, pool, transfer fee, administrator, proxy, pause, initializer, or public burn function.

## Fixed deployment parameters

| Parameter | Value |
| --- | --- |
| Application contract | `PlaneLyricCellNFT` |
| Network | Ethereum mainnet, chain ID `1` |
| Constructor arguments / deployment ETH | None / zero |
| Name / symbol | Plane Sound Lyric Cells / PLNLYR |
| Immutable `soundNFT` | `0x7e84608894f8e5138611166845c68C63F5d9B6f5` |
| Immutable `treasury` | `0x293a101C65A367263141E0F354f1c6fCD190CEf3` |
| Maximum supply | 10,000; token IDs begin at 1 |
| Mint payment | Exactly `0.005 ether`; both underpayment and overpayment revert |
| Linked mint allocation | 7,000 bps parent holder / 1,500 bps parent composer / remainder treasury |
| Secondary royalty | 200 bps, to the immutable treasury |
| Clock metadata | 27 frames/second; 54,000 samples/second |
| Compiler | Solidity 0.8.26, optimizer 200 runs, via IR, Cancun, metadata hash disabled |

The royalty recipient is always treasury, for minted and unknown IDs alike, as required by the mainnet brief. `royaltyInfo` returns `floor(salePrice / 50)`, including the full uint256 range. Royalties are advisory ERC-2981 information: marketplace payments do not automatically enter the mint-fee credit ledger.

## Mint and data interface

Anyone may call `mintLyricCell(uint256 soundTokenId, LyricCellInput input)` with the exact fee. Minting safely delivers the NFT to the caller, so contracts minting must implement `onERC721Received`.

```solidity
struct LyricSlice {
    uint16 beatStart;
    uint16 beatEnd;
    uint32 frameStart;
    uint32 frameEnd;
    uint64 sampleStart;
    uint64 sampleEnd;
    uint8 cellCount;
    uint16 eventCount;
    uint8 voice;
    string lyricLine;
}
struct LyricCellInput {
    string title;
    string artist;
    uint8 sourceKind;
    string scaffoldCid;
    uint16 totalBeats;
    LyricSlice[] slices;
}
```

- Title: 1–64 bytes; artist: 1–48 bytes; every lyric line: 1–96 bytes. Safe ASCII means printable bytes `0x20` through `0x7e`, excluding `<`, `>`, double quote, apostrophe, and backslash, matching the baseline text policy. Ampersands are accepted and escaped in SVG. JSON losslessly escapes `#`, `%`, and `?` to avoid data-URI delimiters.
- `sourceKind`: 0 original-synthesis, 1 local-file, 2 public-stream, 3 dht-magnet. This describes provenance; it neither proves rights nor stores/loads a media URI, audio, video, magnet payload, cell geometry, or event payload. Only the requested text, ranges and counts are stored.
- `scaffoldCid`: optional, at most 96 ASCII bytes, one uniform-case base32 or base58btc alphabet component. It follows the baseline alphabet validation and does not verify a CID multicodec, content hash, availability, or licensing. Empty is supported.
- `totalBeats`: 1–1024. There must be 1–8 slices. Each satisfies `beatStart < beatEnd <= totalBeats`, `frameStart < frameEnd`, `sampleStart < sampleEnd`, `cellCount` 1–16, `eventCount` 1–256, and `voice` 0–6.
- Frame and sample indices use uint32 and uint64 respectively. No extra conversion/rounding, global ordering, coverage, non-overlap, or timing-ratio constraint is imposed: these were not required, and source selections may overlap. The 64-beat reference is an example, not a fixed supply-wide duration.

`scaffoldHash(input)` validates and returns **`keccak256(abi.encode(input))`**, in the exact declaration order above. Slice order is significant. This is a commitment to the compact on-chain projection, not the fetched JSON bytes or external CID content. It excludes the parent sound-token link and minter, so the same scaffold cannot be reminted with another parent or another wallet. There is no trimming, case normalization, or packed encoding. Typed re-encoding makes aliases, relocation, string padding and trailing calldata irrelevant to identity.

`scaffold(tokenId)` returns the entire stored value. `scaffoldHashOf`, `scaffoldClaimed`, `soundTokenIdOf`, `creatorOf`, and `totalSupply` provide indexable identity data. Changing any scaffold field can produce a new edition. Deduplication is exact, not semantic or musical similarity detection. Permissionless public mints are first-come: another account can front-run a disclosed scaffold at its own mint expense. There is no reservation or authorship attestation.

## Funds and composability

`0` is the specified standalone sentinel; no parent call is made and all fees are credited to treasury. For a nonzero ID, the contract reads live `soundNFT.ownerOf(id)` and `soundNFT.creatorOf(id)` at mint, requires nonzero results, and credits the corresponding addresses. Failure of either read reverts the entire mint. It does not mint, wrap, hold, approve, or transfer the parent NFT.

Each linked mint adds `fee * 7000 / 10000` to the current holder, `fee * 1500 / 10000` to the composer, and everything left to treasury. At this fixed fee those shares are `0.0035`, `0.00075`, and `0.00075 ETH`. The subtraction formula assigns any rounding dust to treasury. Overlapping roles add into the same balance. Parent transfers affect future mints only. Lyric-Cell transfers change NFT ownership but never move prior credits or the royalty recipient.

Only a credited address may call `withdraw()` for its own entire balance, sent to itself. There is no third-party withdrawal, beneficiary override, sweep, or push payment during mint. Credits and `totalPendingWithdrawals` are settled before external calls; mint and withdrawal share a reentrancy guard. A rejected ETH transfer reverts that withdrawal and restores the credit without blocking other payees. Safe-mint rejection rolls back the full mint, scaffold claim, and all credits.

Without forced ETH, contract balance equals outstanding credits. Unavoidable force-sent ETH is excess, creates no credit, and is unrecoverable. A payee contract must be able to initiate withdrawal and receive ETH; an incapable or permanently refusing payee's funds remain credited. In particular, unsafe transfer of a parent NFT to an incapable address can make that address's future share inaccessible. There is deliberately no admin recovery path.

## Metadata and graph

`tokenURI` returns `data:application/json;utf8,` followed by JSON. `properties.scaffold` contains schema, title, artist.name, source.kind, numeric sourceKind, scaffoldCid, totalBeats, frameRate, sampleRate, and slices with `ein` timing ranges and all counts, voices and lyric lines. The parent ID and ABI scaffold hash appear under `properties`. The SVG image is Base64, requiring no external fetch. This is the requested compact schema projection, not a claim that omitted reference fields or media can be reconstructed.

Both serializers use bounded append-only buffers, copying each fragment once without repeatedly copying accumulated output. JSON capacity is 32,768 bytes and SVG capacity 16,384 bytes. The entire storage scaffold is read once per URI. Tests parse all rendered fields back and check the worst-case text expansion, index widths, slice counts and a call capped below 16.77 million gas.

The card's cells are fixed six-vertex polygons, row-major, numbered 1–16, with 24 fixed orthogonal edges. A slice activates its first `cellCount` cells; each cell displays the sum of event counts from its activating slices. The last activating slice supplies its voice colour (glass, bell, kalimba, marimba, musicbox, pad, knock, indexed 0–6 as in the baseline). Inactive cells are grey. This deterministic visualization summarizes counts; it does not invent the omitted events, geometry, audio or lyrics. Metadata never changes after mint, so ERC-4906 update events are not emitted. ERC-721 mint/transfer events suffice for those operations.

## Build and verification

Dependencies are ordinary vendored files, with no submodule or package installation needed. See [DEPENDENCIES.md](DEPENDENCIES.md) for revisions and licenses. No FFI, filesystem cheatcode permissions, network aliases or environment-dependent unit tests are configured.

```sh
forge build
FOUNDRY_FUZZ_SEED=0xd4e8d1fdefbc34ad5622ae0164c90f7cb627ed7b5fcdf9cb249804acd1660430 forge test
forge fmt --check
```

The verified local run completed 74 tests with zero failures and one expected fork-suite setup skip; the separately run mainnet fork suite passed all five tests. Both invariant groups completed 14,336 calls with zero unexpected handler reverts. See [REVIEW.md](REVIEW.md) for gas, size and test evidence.

The offline suite covers success/failure, all validation boundaries, unsafe text, parent failures, transfer authorization, royalties, role aliases, canonical ABI encodings, callback attacks, reverting recipients, insufficient gas, maximum rendering, deployment restrictions, and fund/ownership/data invariants. Fuzz runs: 512. Invariant runs: 128 at depth 64, failing on any unexpected revert. The full-cap test performs all 10,000 real mints with aggregate test-transaction gas metering suspended; individual mint/view gas tests retain normal metering.

Mainnet integration tests explicitly skip on the default local chain. Run them on the pinned mainnet fork; every mint and transfer stays in local fork state:

```sh
FOUNDRY_FUZZ_SEED=0xd4e8d1fdefbc34ad5622ae0164c90f7cb627ed7b5fcdf9cb249804acd1660430 \
forge test --match-contract MainnetIntegrationTest \
  --fork-url '<Ethereum read-only RPC URL>' --fork-block-number 26716496 \
  --no-storage-caching -vv
```

This integration suite uses the real mainnet dependency at the binding address, verifies its runtime hash, and performs no code replacement or mocked calls. The separate offline regression suite retains the pinned source's test-only parent doubles for impossible/malformed responses, role permutations, reentrancy, and gas failure scenarios. They are confined to `test/` and are never deployment dependencies. The application constructor and deployment script have no mock selection or configurable parent address.

The fork tests create a single-degree basic exercise using the real parent ABI, transfer that parent, mint linked Lyric-Cells, inspect allocations and withdraw locally. They also check standalone minting, missing parents, refusing payees, treasury/creator aliasing, and treasury royalties. [docs/mainnet-baseline.json](docs/mainnet-baseline.json) records the observed live code hash, supply and identity at block 26,716,496.

This promotion starts from [commit 9564be79adf5e28b8b50e4e5de187158dba4a7da](https://github.com/identity-md-launches/launch-3921-build-test-independently-review/tree/9564be79adf5e28b8b50e4e5de187158dba4a7da). The mainnet address, treasury royalty recipient and polygon renderer differ from that Sepolia source. [docs/PROMOTION.md](docs/PROMOTION.md) explains the changes and reference provenance. The source scaffold is [the Lyric-Cells reference](https://pds.ein.place/drop/explore/einvideos/lyric-cells/scaffold.json); neither source is fetched by the contract or required for offline tests.

See [REVIEW.md](REVIEW.md) for evidence, trust assumptions, limitations, and the independent review gate.

## After launch

No setters, initialization, ownership transfer, or privileged ongoing action exists. The authorized IdentityMD launch service must perform the final independent review, build the pinned creation bytecode, deploy only `PlaneLyricCellNFT` on Ethereum mainnet (chain ID 1) with no constructor arguments and zero ETH, publish its confirmed address/receipt, and verify source with the same compiler settings. This worker does not hold a key, broadcast, write a launch manifest, or invent a deployment address.

Before release, confirm the live parent address/code and treasury against the table, and confirm the deployed name, symbol, fee, supply limit, interfaces and immutable getters. `forge script script/DeployPlaneLyricCellNFT.s.sol:DeployPlaneLyricCellNFT` is a local-only deployment rehearsal; it deliberately contains no broadcast or environment lookup. [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) provides the handoff checklist.

Payees are responsible for calling `withdraw()` and maintaining a wallet able to receive ETH. Minters must ensure the supplied text/provenance is appropriate and preserve any referenced off-chain scaffold content. Indexers and frontends should use the deployed address from the launch receipt, preflight `scaffoldHash`, send the exact fee, and use the schema/tuple documented above. On-chain minting and URI rendering do not depend on an external storage operator.
