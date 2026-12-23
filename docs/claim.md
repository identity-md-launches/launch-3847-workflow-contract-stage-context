# PLACE claim integration

Use the [PLACE ABI](abi/PersonalSuperpositionToken.json) and the collection address from the verified deployment handoff. The ERC-20 address belongs to a separate asset. No live contract address is available at the source stage.

## Before requesting a transaction

1. Connect the injected wallet and confirm chain ID `11155111`. Use the wallet for every chain read. Refresh all eligibility state on account or chain changes.
2. Load the published [allowlist](../data/allowlist.json) locally. Import `buildTree` and `proofRoot` from [tree.mjs](../tools/tree.mjs), retaining its local vendor directory. Rebuild the tree in the browser. Require the computed root, [published root](../data/tree.json) and the result of `merkleRoot()` to agree. On mismatch, disable claiming and surface a configuration error.
3. Use the lowercase connected address to read `tree.proofs[account]`. Query `hasClaimed(account)` even when `balanceOf(account)` is zero. Show **already claimed** if true and use `claimedTokenId(account)` to recover the original ID. Show **not listed** if the proof is missing. An empty array is a valid proof.
4. Require `proofRoot(account, proof)` to equal the on-chain root before showing **eligible**. Send `claim(proof)` from that account with zero ETH only on user action. The caller pays network gas. Claiming needs no ERC-20 approval or other transaction.

## Receipt and content

Wait for a successful receipt. Filter by the collection emitter and event signature `Claimed(address,uint256)`. The topics are in this order.

| Index | Content |
|---|---|
| 0 | `0xd8138f8a3f377c5259ca548e70e4c2de94f129f5a11036a15b69513cba2b426a` |
| 1 | Claimant, left-padded to 32 bytes. Match it to the submitting account. |
| 2 | Token ID as a uint256 |

Use that ID for `tokenURI(id)` and `contentHash(id)`. Strip the literal `data:application/json;base64,` prefix. Decode the base64 into bytes, hash those bytes with Ethereum Keccak-256 and parse the same bytes as UTF-8 JSON. Hashing a reserialized object, the data URI or a string with an extra newline changes the digest.

Render `name`, `tile`, `words`, `$PLACE` and `bound_key` as text. Display the local digest and whether it matches `contentHash(id)`. Return that local digest from the page's claim function. All assets and code can be served locally from the site bundle, including the tree module and its Keccak implementation.

## Place 1 verification vectors

These are expected contract outputs for the specified constructors. Each JSON value is one line with no trailing newline.

Before the claim the content hash is `0x70b1815b221aa35ba9bfd04fc75742b690355aa3b58c9df7d2a0179079b4165c`.

```json
{"name":"Place 1","tile":"aperiodic-01","words":["arc","arc","arc"],"$PLACE":1,"bound_key":null}
```

After the claim the content hash is `0xbe4e0524561afcfe2d5b9d79e825379c0d1c56a51ba77c18ec3158588776f42a`, including after any later transfer.

```json
{"name":"Place 1","tile":"aperiodic-01","words":["arc","arc","arc"],"$PLACE":1,"bound_key":"0x293a101c65a367263141e0f354f1c6fcd190cef3"}
```
