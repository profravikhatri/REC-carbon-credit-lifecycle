# Security and research limits

1. Verifier signature means an authorized verifier signed the claim; it does not prove the sensor or meter is honest.
2. `meterCommitment` is a commitment/hash input; the contract does not fetch or authenticate meter data.
3. `carbonCredits` is a research-model unit. No conversion factor, methodology, additionality, baseline, or legal registry eligibility is enforced.
4. Cross-registry validation calls a peer contract interface. It does not handle chain bridges, finality proofs, stale responses, bridge compromise, or live external registries.
5. Admin/verifier trust, key custody, rotation, revocation, and emergency response require a governance design.
6. The models are research prototypes, not audited production contracts.
7. Results must state attack denominators and conditions. A test passing means the asserted behavior held in that test—not that the system is universally secure.
