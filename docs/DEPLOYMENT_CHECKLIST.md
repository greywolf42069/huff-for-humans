# Deployment and release checklist

This checklist is for reproducible local or test-network deployment experiments. It is not a recommendation to deploy the example with assets at risk.

## Before building

- [ ] Start from a clean checkout and record the full Git commit SHA.
- [ ] Initialize submodules recursively and record the forge-std gitlink revision.
- [ ] Confirm `huffc 0.3.2`, Foundry `1.10.1`, and test compiler `solc 0.8.28`.
- [ ] Confirm the configured EVM target is Cancun.
- [ ] Run `make verify-bytecode` and `make test`; require zero failures and zero skips.
- [ ] Review the current audit findings and open questions in [AUDIT.md](../AUDIT.md).

## Deployment invariants

- [ ] Send exactly zero native ETH with the deployment transaction. The constructor is nonpayable and rejects nonzero call value.
- [ ] Confirm the deploying address is the intended initial owner; ownership is initialized from `CALLER`.
- [ ] Confirm initial total supply is zero.
- [ ] Confirm deployed runtime size is nonzero and below the EIP-170 limit of 24,576 bytes.
- [ ] Read back `owner()`, `totalSupply()`, `name()`, `symbol()`, `decimals()`, and `DOMAIN_SEPARATOR()`.
- [ ] Record the deployment chain ID and verifying-contract address used in the EIP-712 domain.
- [ ] Verify that permit signatures are generated for this exact chain ID and contract address.

## Operational limitations

- There is no receive/fallback function and no native-ETH withdrawal function.
- The constructor and runtime dispatcher reject ordinary calls carrying native ETH. ETH forcibly sent through EVM mechanisms can still become trapped.
- The owner has unrestricted mint authority; this example has no supply cap.
- Permit supports EOA ECDSA recovery only; it does not implement EIP-1271 contract-wallet signatures.
- EIP-712 chain separation relies on chain-ID uniqueness. Forks retaining the same chain ID and verifying-contract address are not distinguished.
- Reproducible tests and bytecode verification do not constitute a third-party security audit or formal verification.

## Release evidence to publish

A release record should include the source SHA, Huff compiler version and archive checksum, Foundry/solc versions, EVM target, submodule gitlink, exact build/test commands, test/fuzz totals, creation/runtime bytecode hashes and sizes, and the complete CI run URL.
