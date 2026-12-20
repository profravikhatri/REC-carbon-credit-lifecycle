# REC–Carbon Claim Lifecycle: Solidity / Foundry Validation Package

This is a clean reproducible Solidity project package based on the research prototype. It is prepared for an EVM test run, with contract sources, adversarial tests, Foundry configuration, CI workflow, and a results-report template.

## Evidence status
**Not yet compiler- or EVM-validated in the authoring environment.** This environment has no `forge` or `solc` executable, and GitHub's connected integration returned 403 on branch/file writes. Therefore no test pass, gas figures, or attack rejection percentages are claimed here. The GitHub Actions workflow runs the build, tests, and gas report when this package is pushed to a GitHub repository.

## Run locally
Install Foundry (https://getfoundry.sh), then:

```bash
forge --version
forge build
forge test -vv
forge test --gas-report
```

## Contract scope
- REC issuance requires verifier signature, account nonce, contract address, chain ID, registry ID, source unit, producer, energy quantity, interval, and meter commitment binding.
- REC transfer checks current ownership and prevents transfer after retirement.
- REC retirement and linked carbon-claim minting happen in a single transaction.
- Unique source-unit IDs and one-use claim guards prevent duplicate issuance / repeated claims inside this contract.
- Cross-registry model requires a peer registry to confirm retirement and binds the expected peer registry identifier.

## Important limitations
- Signature proves verifier authorization only; it is not physical meter truth.
- Carbon credit conversion and environmental eligibility are inputs governed by external rules, not independently proven by the contract.
- Cross-registry contract is a peer-interface prototype, not a live bridge or second-chain test.
- Local EVM tests do not establish production security, legal REC eligibility, or real-time finality.
- Use test output and raw logs from the actual workflow as the empirical Results section. Do not copy Python pilot percentages into Solidity results.
