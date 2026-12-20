# EVM Results — populate only from a completed Foundry run

## Execution environment
- Commit SHA:
- GitHub Actions run URL / local log:
- Foundry version:
- Solidity compiler version:
- Optimizer settings:
- EVM version / chain configuration:
- Test suite count:

## Build and tests
- Build status:
- Tests passed:
- Tests failed:
- Tests skipped:
- Fuzz/invariant runs (if added):

## Lifecycle and attack test outcomes
| Scenario | Attempts | Rejected/expected revert | Invalid state observed | Test evidence |
|---|---:|---:|---:|---|
| Invalid verifier | | | | |
| Nonce replay | | | | |
| Duplicate REC ID | | | | |
| Claim before issue | | | | |
| Double retirement/mint | | | | |
| Zero-credit mint | | | | |
| Unauthorized owner | | | | |
| Peer not retired | | | | |
| Cross-registry replay | | | | |

## Gas / performance
| Operation | Gas used | Measurement method |
|---|---:|---|
| Issue REC | | Foundry gas report |
| Transfer REC | | Foundry gas report |
| Retire and mint | | Foundry gas report |
| Peer-registry claim | | Foundry gas report |

No throughput or real-world finality claim should be made from a unit-test gas report. EVM local test runtime is not production transaction latency.
