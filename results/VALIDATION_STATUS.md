# Validation status

Prepared on 2026-12-20.

| Check | Status |
|---|---|
| Contract/test/Foundry package created | Prepared |
| Source code static review | Completed at authoring level |
| Foundry compiler/build | **Pending CI or local Forge run** |
| Unit/adversarial EVM tests | **Pending CI or local Forge run** |
| Gas report | **Pending actual execution** |
| Workflow results artifact | **Pending GitHub Actions run** |
| Security audit | Not performed |
| Live chain / multi-registry bridge test | Not performed |

No tests are marked PASS until a real `forge build` / `forge test` run produces output. This file is intentionally a status ledger, not fabricated results.

Test suite targets:
- signed REC issuance and linked retirement/mint;
- invalid signer;
- nonce replay;
- duplicate source ID;
- claim attempt before issuance;
- repeated retirement/claim;
- zero-credit attempt and state rollback;
- ownership transfer authorization;
- peer registry retirement gating and single-use claims;
- comparison baseline mint without retirement;
- auction settlement without retirement validation.

Potential compiler/runtime issues discovered in review should be fixed after the first actual CI run. Preserve workflow logs and update this status with run URL, commit SHA, tool versions, exact passed/failed/skipped counts, and gas results.
