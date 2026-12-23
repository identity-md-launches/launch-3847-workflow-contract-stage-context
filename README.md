# Personal Superposition Token

The Sepolia project has one application contract, the **PLACE** ERC-721 collection. Its 3,000 places exist at deployment. The launch also requires a separate **P$T** ERC-20. Holding the ERC-20 gives no claim or governance rights.

**Only Place 1 can be claimed in this release.** The supplied launch address is the sole member of the immutable Sepolia tree. After its claim, places 2 through 3,000 stay in the collection permanently. There is no mechanism to replace the tree, recover inventory or reset a claim.

## Deployment inputs

Chain **11155111** (Sepolia), launch kind `evm_project`. The factory deploys these in order, sending no ETH and making no initialization calls.

| Contract and ABI | Constructor arguments in order | Purpose |
|---|---|---|
| [LaunchToken](docs/abi/LaunchToken.json) | None | Fixed ERC-20 supply, name `Personal Superposition Token`, symbol `P$T` |
| [PersonalSuperpositionToken](docs/abi/PersonalSuperpositionToken.json) | `address treasury_`, `bytes32 merkleRoot_` | ERC-721, name `Personal Superposition Token`, symbol `PLACE` |

| PLACE input | Value |
|---|---|
| `treasury_` | `$owner`, resolving to `0x293a101c65a367263141e0f354f1c6fcd190cef3` |
| `merkleRoot_` | `0x994fd80a624ff4d46c9f1ef16a202ca22b935a087f9ec448b405507c4588efdc` |

These are public immutables, readable with `treasury()` and `merkleRoot()`. The treasury receives ETH and has no administrative authority. Both contracts have no owner, roles, setters for configuration, pause, upgrades, future issuance or burn. [PlaceMetadata](src/PlaceMetadata.sol) compiles into the collection. There are no library deployments or linked addresses.

### Factory responsibilities

The [ERC-20](src/LaunchToken.sol) issues exactly 1,000,000,000 tokens at 18 decimals (`10^27` minor units) to its deploying factory once. Transfers are fee-free. The factory allocates 10% to the swarm via its MerkleDistributor, 80% to liquidity and 10% to the paying wallet under the launch policy. The PLACE collection has no allocation. The factory's distributor and pool guard are separate from the PLACE claim tree.

The native ETH pool has fee `12500` (1.25%) and tick spacing `60`. The manifest price field is `79228162514264337593543950336`. The deployer derives the effective opening price from the 20 ETH opening cap and currency ordering. Use the actual pool key from the service handoff. Pool fees and the collection's transfer tithe are independent.

## Claims and custody

[PersonalSuperpositionToken.sol](src/PersonalSuperpositionToken.sol) records one inventory balance and emits one ERC-2309 `ConsecutiveTransfer(1, 3000, address(0), address(this))` during construction. Every ID from 1 through 3,000 has an owner. Unclaimed IDs resolve to the collection without per-ID writes. `totalSupply()` always returns 3,000.

The caller submits `claim(bytes32[] proof)` with zero ETH. A valid claim moves the next ID, starting at 1, from inventory to that caller. It returns the ID and emits `Transfer`, `Claimed` and ERC-4906 `MetadataUpdate` in that order. There is no claim payment or receiver callback. A contract claiming for itself must be able to manage its NFT. Transactions are ordered by execution. Changing ownership never changes the original claimant, consumes a buyer's eligibility or restores a seller's eligibility.

### Offline Merkle tree

The published [allowlist](data/allowlist.json) is a JSON array. The [tree file](data/tree.json) contains the lowercase hex root and a map of normalized addresses to bottom-up proofs. Regenerate and independently check the single leaf from the project root.

```sh
node tools/generate-tree.mjs data/allowlist.json
cast keccak 0x293a101c65a367263141e0f354f1c6fcd190cef3
```

The [CLI](tools/generate-tree.mjs) accepts any nonempty JSON array of valid, nonzero 20-byte hex addresses. The [browser-compatible module](tools/tree.mjs) lowercases, deduplicates and sorts addresses ascending before hashing their raw 20 bytes once with Keccak-256. It groups adjacent nodes, hashes each pair in ascending bytes32 order and promotes a lone node unchanged. Proofs omit absent siblings. For the single Sepolia member the leaf is the root and the proof is `[]`.

No network or package installation is needed. The JavaScript uses `sha3.js`, `_u64.js` and `utils.js` from `@noble/hashes` version 2.0.1, vendored with the [MIT license](tools/vendor/noble-hashes/LICENSE). The dependency is confined to the offline and browser tools.

## Provisional metadata rule

No per-place records were supplied. This rule is **provisional** for the design and becomes fixed in the deployed code. For ID `N`, the name is `Place N`. Index `(N - 1) mod 28` selects the tile in sequence from `aperiodic-01` through `aperiodic-05`, then `eintile-02` through `eintile-24`.

The three words form a JSON array. Write `N - 1` as three zero-padded hexadecimal digits, most significant first. Each digit from `0` through `f` indexes this chosen list in order.

```text
arc beam coil dart edge fold grid hat iris join kite loop mesh node orbit path
```

`$PLACE` is the number 1. `bound_key` is initially JSON null, then the original claimant's lowercase `0x` address forever. `tokenURI(id)` wraps the compact JSON bytes in a base64 data URI. `contentHash(id)` is Keccak-256 of those exact decoded bytes. [Claim integration](docs/claim.md) includes the JSON and hash before and after the Sepolia claim.

## Transfers, tithe and royalty

The holder, its approved address or an authorized operator can call `transferFrom` or either `safeTransferFrom` overload. All three are payable. Approval allows free transfers too. There is no price enforcement or collection on payments made elsewhere.

* Of `msg.value`, the treasury receives `floor(value × 200 / 10000)` and the previous owner receives the entire remainder. This is exactly `value / 50` with integer division, including at the largest possible ERC-2981 quote. `royaltyInfo(id, price)` reports the treasury and this same rate without moving funds.
* Zero payments are skipped. When the treasury is also the seller it receives both shares. The collection retains none of the transfer value. Plain ETH sends revert and there is no recovery path for funds forcibly sent to the contract.
* Ownership, balances and token approval update before the calls. A transfer lock covers both ETH payments and the safe receiver callback. Failed payments or rejected safe receipts revert the whole transfer, including earlier payments. A payee refusing ETH can block a paid sale. Zero-value transfers still work.
* Transfers to the zero address or back to collection custody are rejected. Safe transfers to contracts require the ERC-721 receiver selector. Use safe transfers for contract recipients since ordinary transfers omit the receiver check. Receivers must wait until settlement completes before forwarding a place.

## Build and verification

Foundry uses Solidity 0.8.26, Cancun, the optimizer at 200 runs and `bytecode_hash = "none"`. Solidity sources and tests have no external dependencies. With the compiler already installed, all commands run locally. The tooling checks use Node.js and Foundry's `cast`.

```sh
forge build
forge fmt --check
export FOUNDRY_FUZZ_SEED=0x6472f7be1ce3198dc1c7748fd21a5036180465e3ea91941fea803e3649fdc3e0
forge test -vv
forge test --match-test testFuzz --fuzz-runs 10000 -vv
node --test --test-reporter=spec test/Tooling.test.mjs
```

[Full test output](docs/test-output.txt) includes the local collection CREATE gas measurement. The deployment test adds a conservative transaction calldata allowance and checks the 16,777,216 gas cap. The separate inventory exhaustion test performs 3,000 claims against a test-only tree. Its aggregate gas is unrelated to deployment.

To refresh the ABI exports after a source change, run the following and repeat the tooling checks.

```sh
forge inspect LaunchToken abi --json > docs/abi/LaunchToken.json
forge inspect PersonalSuperpositionToken abi --json > docs/abi/PersonalSuperpositionToken.json
```

Forge lint flags external calls, a variable ETH destination and division before multiplication. The post-call storage write clears the transfer lock. Only the immutable treasury and the validated previous owner receive transfer proceeds. The base64 encoder deliberately rounds up to whole three-byte groups before allocating four characters per group. Tests cover reentry, payment and receiver failures, as well as all three padding cases. These checks do not replace independent review.

## After launch

No owner setup is required or possible. The manifest and independent review stages precede service deployment. No transaction was broadcast in this source stage, so there is no live deployment receipt yet.

The deployment service should publish the Sepolia chain ID, deployed PLACE address, transaction hash, actual deployer and both constructor arguments above from the verified launch. Record the factory separately from the transaction sender. Verify the collection address against the ERC-2309 log emitter and read back the treasury, root and supply. The site stage uses this address, publishes the generator, allowlist and tree alongside the site, and performs chain reads through the injected wallet.
