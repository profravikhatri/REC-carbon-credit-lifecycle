# Research-aligned REC lifecycle Solidity prototype

## Where to paste
In your GitHub repository `REC-carbon-credit-lifecycle`:
1. Open the repository and click **Add file → Create new file**.
2. Set the filename exactly to `src/ResearchAlignedRECLifecycle.sol`.
3. Paste the complete Solidity source from this package's `src/ResearchAlignedRECLifecycle.sol`.
4. Commit it to a new branch (recommended: `research-scope-alignment`), not directly to `main`.
5. Keep your existing `src/LinkedRECSystem.sol` for comparison/history; do not overwrite it yet.
6. Add tests in `test/ResearchAlignedRECLifecycle.t.sol` (starter test file is included).
7. Run `forge build` and `forge test -vv` locally or let GitHub Actions run after adding a Foundry workflow.

## Scope
- LIM: unique REC/source unit, Issued → Listed → Sold → Retired, one-time claim issuance.
- CRM: local source-unit uniqueness and optional peer registry retirement/claim-consumed check. Direct peer calls only; not a bridge.
- TMEC: generation/use interval overlap in basis points and threshold gate.
- MET: evidence-status lifecycle. Verifier signs status/evidence hash, but meter truth is not proven by the contract.
- Carbon/REC eligibility: represented as externally approved units signed by the configured verifier over the claim quantity, REC/source identity and use interval. The contract bounds quantity to energy × configured conversion scale but does not determine legal or scientific eligibility.

## Parameters to justify in paper
- `creditUnitsPerKWh`: conversion scale; research parameter, not an asserted universal factor.
- `defaultOverlapBps`: temporal match threshold 0–10,000; preregister and justify.
- `externallyApprovedEligibilityUnits`: external methodology/registry result. Do not call this on-chain verified carbon credit.
- generation/use timestamps are Unix seconds, start inclusive and end exclusive.
- `energyWh` integer; energy-to-claim max = energyWh × creditUnitsPerKWh / 1000.

## Validation caution
This package has not been compiler- or EVM-tested in this environment. Do not report tests as passed or claim production security. Run Foundry first, inspect compile warnings, add test coverage, and document any revisions.
