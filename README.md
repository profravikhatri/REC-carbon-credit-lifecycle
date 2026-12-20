# Linked REC / carbon-credit pilot

**Scope:** deterministic-seed state-machine simulation, not Solidity/EVM security validation.
Dataset cutoff is inclusive through **10 December 2026**. Energy unit `q=1 kWh`, interval `0.25 h`, and screening limits and `MAX_ROWS=100` are provisional pilot placeholders.

## Models
1. `baseline_unique_id_only`: unique IDs, mint not coupled to retirement (comparison baseline).
2. `linked_retirement_single_registry`: state progression and mint+retire coupling in one modeled ledger.
3. `linked_retirement_shared_registry`: linked rule plus simulated peer-registry duplicate check.

## Run
```bash
python -m pip install -r requirements.txt
python pilot.py --data "../GSCROF_benchmark_95556(5).csv" --out results
```
Outputs `simulation_results.csv` and `dataset_audit.csv`. Seeds 0–29.

## Important validation boundary
The Python model does **not** validate deployed Solidity, EVM atomicity, consensus ordering, gas, confirmation delay, throughput, signature key management, oracle integrity, or production cross-registry interoperability. Those require a test chain, compiled contract, adversarial tests, and a documented threat model. `bad_meter_claim` is not a trustworthy meter oracle test; it demonstrates that ledger rules alone cannot establish sensor truth. No benchmark measurement status is established by the CSV alone.

## Required author decisions before publication
- Verify dataset definition: power is interval average; negative values and anomaly flag meaning; carbon proxy units; provenance/measurement vs synthetic status.
- Freeze thresholds, q, carry-forward rule, attacker rates, batch size and workloads before final experiments.
- Add actual Solidity implementation and run tests on a local EVM (e.g. Foundry/Hardhat); record compiler, chain config, gas and latency.
- Add signature validation, role permissions, registry identity, atomic mint-retire and cross-registry oracle/bridge assumptions.
- Report attack denominators, Wilson intervals, false rejection, violations, and per-seed raw results.
- Treat future 2027 publications as unavailable as of 20 Dec 2026; verify references in IEEE Xplore, Scopus and Web of Science before citing.

This repository does not claim plagiarism-free or AI-detector-free text. Scientific originality and citations require author review and source verification.

**Signature caveat:** this pilot uses a marker to exercise a signature-required branch; it does not cryptographically validate signatures. Replace with real signature verification in Solidity/tests before security claims.
