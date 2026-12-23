// This module can also run in a browser. All hashing is local.
import { keccak_256 } from "./vendor/noble-hashes/sha3.js";
import { bytesToHex, hexToBytes } from "./vendor/noble-hashes/utils.js";

function normalize(address) {
  if (typeof address !== "string" || !/^0x[0-9a-f]{40}$/i.test(address) || /^0x0{40}$/i.test(address)) {
    throw new TypeError("Expected a nonzero 20-byte hex address with 0x prefix");
  }
  return address.toLowerCase();
}

function hash(hex) {
  return "0x" + bytesToHex(keccak_256(hexToBytes(hex)));
}

function leaf(address) {
  return hash(address.slice(2));
}

function pair(a, b) {
  // Both are lowercase, fixed-width hex, so string order equals bytes32 order.
  return hash(a < b ? a.slice(2) + b.slice(2) : b.slice(2) + a.slice(2));
}

export function proofRoot(address, proof) {
  if (!Array.isArray(proof)) throw new TypeError("Expected a proof array");
  let node = leaf(normalize(address));
  for (const sibling of proof) {
    if (typeof sibling !== "string" || !/^0x[0-9a-f]{64}$/i.test(sibling)) {
      throw new TypeError("Expected a bytes32 proof element");
    }
    node = pair(node, sibling.toLowerCase());
  }
  return node;
}

export function buildTree(input) {
  if (!Array.isArray(input) || !input.length) throw new TypeError("Expected a non-empty address array");
  const addresses = [...new Set(input.map(normalize))].sort();
  const proofs = Object.fromEntries(addresses.map(address => [address, []]));
  let nodes = addresses.map(leaf);
  let width = 1;
  while (nodes.length > 1) {
    // Each node covers up to 'width' consecutive addresses in the original order.
    for (let i = 0; i < addresses.length; i++) {
      const index = Math.floor(i / width);
      const sibling = nodes[index % 2 ? index - 1 : index + 1];
      if (sibling !== undefined) proofs[addresses[i]].push(sibling);
    }
    const parents = [];
    for (let i = 0; i < nodes.length; i += 2) {
      parents.push(i + 1 === nodes.length ? nodes[i] : pair(nodes[i], nodes[i + 1]));
    }
    nodes = parents;
    width *= 2;
  }
  return { root: nodes[0], proofs };
}
