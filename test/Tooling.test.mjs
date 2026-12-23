import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { buildTree, proofRoot } from "../tools/tree.mjs";

const read = file => JSON.parse(readFileSync(file, "utf8"));
const castHash = value => execFileSync("cast", ["keccak", value], { encoding: "utf8" }).trim();
const account = "0x293a101c65a367263141e0f354f1c6fcd190cef3";

test("Sepolia file, CLI, single leaf and empty proof agree with cast", () => {
  const input = read("data/allowlist.json");
  assert.deepEqual(input, [account]);
  const expected = { root: castHash(account), proofs: { [account]: [] } };
  assert.deepEqual(buildTree(input), expected);
  assert.deepEqual(read("data/tree.json"), expected);
  assert.deepEqual(JSON.parse(execFileSync(process.execPath, ["tools/generate-tree.mjs", "data/allowlist.json"])), expected);
  assert.equal(proofRoot(account, []), expected.root);
});

test("unsorted inputs, mixed case and duplicates yield ordered proofs with odd nodes promoted twice", () => {
  // Only test-local addresses. Reconstruct the five-leaf shape independently using Foundry.
  const base = BigInt(castHash("local seller").slice(0, 42));
  const addresses = Array.from({ length: 5 }, (_, i) => "0x" + (base + BigInt(i)).toString(16).padStart(40, "0"));
  const { root, proofs } = buildTree([...addresses].reverse().concat(addresses[3].toUpperCase(), addresses[2]));
  assert.deepEqual(Object.keys(proofs), addresses);
  const combine = (...nodes) => castHash("0x" + nodes.map(node => node.slice(2)).sort().join(""));
  const [a, b, c, d, e] = addresses.map(castHash);
  const ab = combine(a, b);
  const cd = combine(c, d);
  const abcd = combine(ab, cd);
  assert.equal(root, combine(abcd, e));
  assert.deepEqual(Object.values(proofs), [[b, cd, e], [a, cd, e], [d, ab, e], [c, ab, e], [abcd]]);
  for (const address of addresses) assert.equal(proofRoot(address, proofs[address]), root);
  assert.notEqual(proofRoot(addresses[0], proofs[addresses[1]]), root);
  assert.notEqual(proofRoot(addresses[0], [...proofs[addresses[0]]].reverse()), root);
});

test("generator rejects empty input, malformed addresses and invalid siblings", () => {
  for (const input of [null, [], account, [account, ""], ["0x" + "0".repeat(40)], [account.slice(2)], [account + "0"]]) {
    assert.throws(() => buildTree(input), TypeError);
  }
  for (const proof of [null, "0x", [account], ["0x" + "g".repeat(64)]]) {
    assert.throws(() => proofRoot(account, proof), TypeError);
  }
});

function checkAbi(name, constructorTypes, expectedFunctions, payable) {
  const abi = read("docs/abi/" + name + ".json");
  const compiled = read("out/" + name + ".sol/" + name + ".json");
  assert.deepEqual(abi, compiled.abi);
  assert.deepEqual(compiled.bytecode.linkReferences, {});
  assert(abi.every(entry => ["function", "constructor", "event", "error"].includes(entry.type)));
  const constructors = abi.filter(entry => entry.type === "constructor");
  assert.equal(constructors.length, 1);
  assert.equal(constructors[0].stateMutability, "nonpayable");
  assert.deepEqual(constructors[0].inputs.map(i => i.type), constructorTypes);
  const functions = abi.filter(entry => entry.type === "function");
  const signature = fn => fn.name + "(" + fn.inputs.map(i => i.type).join(",") + ")";
  assert.deepEqual(functions.map(signature).sort(), expectedFunctions.sort());
  assert.deepEqual(functions.filter(fn => fn.stateMutability === "payable").map(signature).sort(), payable.sort());
  assert.deepEqual(Object.keys(compiled.methodIdentifiers).sort(), expectedFunctions);
}

test("PLACE ABI has exactly the intended selectors, no admin or fallback, and three payable transfers", () => {
  const transfers = [
    "transferFrom(address,address,uint256)",
    "safeTransferFrom(address,address,uint256)",
    "safeTransferFrom(address,address,uint256,bytes)",
  ];
  checkAbi("PersonalSuperpositionToken", ["address", "bytes32"], [
    "approve(address,uint256)", "balanceOf(address)", "boundKey(uint256)", "claim(bytes32[])",
    "claimedCount()", "claimedTokenId(address)", "contentHash(uint256)", "getApproved(uint256)",
    "hasClaimed(address)", "isApprovedForAll(address,address)", "merkleRoot()", "name()",
    "ownerOf(uint256)", "royaltyInfo(uint256,uint256)", "setApprovalForAll(address,bool)",
    "supportsInterface(bytes4)", "symbol()", "tokenURI(uint256)", "totalSupply()", "treasury()", ...transfers,
  ], transfers);
});

test("launch token ABI matches the build and exposes only ERC-20 functions", () => {
  checkAbi("LaunchToken", [], [
    "allowance(address,address)", "approve(address,uint256)", "balanceOf(address)", "decimals()",
    "name()", "symbol()", "totalSupply()", "transfer(address,uint256)", "transferFrom(address,address,uint256)",
  ], []);
});
