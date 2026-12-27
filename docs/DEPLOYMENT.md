# Ethereum mainnet deployment handoff

Status: built for the IdentityMD launch service; this worker has not submitted a deployment transaction. The new NFT's address, transaction hash, explorer verification and independent sign-off must come from the launch workflow, not an assumed address or a local CREATE result.

Deploy exactly one application, `src/PlaneLyricCellNFT.sol:PlaneLyricCellNFT`. Its constructor is nonpayable and takes no arguments. No deployment ETH, linked libraries, extra application contracts, owner role, calls after deployment, or environment configuration are required. The constructor performs no external calls or code-existence checks and works on an empty chain under a factory.

## Reproduction

Use root `foundry.toml`: solc 0.8.26, Cancun, optimizer enabled with 200 runs, via IR, `bytecode_hash = "none"`. Dependencies and remappings are included. Run `forge build --sizes`, the seeded `forge test`, and `forge fmt --check`. Run the separately documented Ethereum mainnet fork test and complete independent adversarial review before release. Local rehearsal:

```sh
forge script script/DeployPlaneLyricCellNFT.s.sol:DeployPlaneLyricCellNFT
```

This script does not broadcast. The launch service owns manifest creation, signing, factory execution, simulation and source verification. Deploy the application's creation code rather than the script contract or any test harness. These names are intentionally distinct.

[build-evidence.json](build-evidence.json) records the local source hashes, creation-code hash and code sizes for comparison with the service's independently reproduced build. It is not a deployment receipt or launch manifest.

## Chain and dependency checks

1. Confirm chain ID 1 and the approved treasury `0x293a101C65A367263141E0F354f1c6fCD190CEf3`.
2. Re-read `0x7e84608894f8e5138611166845c68C63F5d9B6f5`: nonempty code, name `Tiled Planes Sound World`, symbol `PLNSND`, and callable `ownerOf` / `creatorOf`. Compare with [mainnet-baseline.json](mainnet-baseline.json); investigate changes rather than silently switching dependencies. An unminted ID is expected to revert in `ownerOf`.
3. Independently review source, tests, fixed beneficiary, treasury-only royalty recipient, parent snapshot semantics, canonical hash schema, code-size and view-gas evidence. No admin can repair these after deployment.
4. Deploy `PlaneLyricCellNFT` with no arguments, zero ETH and the pinned settings. Record the confirmed chain, address, transaction, block, runtime hash and verification URL in the launch service's deployment record.
5. Read deployed `name`, `symbol`, `soundNFT`, `treasury`, `MINT_FEE`, `MAX_SUPPLY`, `totalSupply`, `totalPendingWithdrawals`, and all advertised interface IDs. At deployment both counters must be zero; `royaltyInfo(0, 1 ether)` must return the fixed treasury and `0.02 ether`. Confirm runtime size ≤24,576 bytes.
6. Verify explorer source and publish the address from the confirmed receipt. Prefer rehearsal/fork mints for smoke testing: a public mint consumes an irreversible unique edition and credits real Ethereum mainnet ETH.

## Operational responsibilities

There is no owner key to deliver or retain, fee change, emergency pause, upgrade, rescue, or scheduled maintenance. Treasury and parent beneficiaries initiate their own withdrawals. A refusing recipient is isolated but must recover its own receiving capability. Unsafely transferring NFTs or other assets into this contract may permanently strand them. Forced ETH cannot be swept. The service and frontend must never advertise a local rehearsal address as deployed.

The default test suite is offline. The optional fork command takes an RPC URL at invocation time, not from a committed secret or environment lookup inside tests. No private key, attestation, signer, or factory credential is needed by the worker.
