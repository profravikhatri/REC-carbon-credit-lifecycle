Deployment/test workflow (Foundry)

1. Install Foundry from its official documentation.
2. From repository root run: `forge build`
3. Run tests: `forge test -vv`
4. Capture reproducible report: `forge test --json > evm_test_results.json`
5. Record exact `forge --version`, compiler version, OS, test output, commit hash and date in the paper appendix.

Do not describe tests as passed unless commands complete successfully in your own environment and the output is archived. The contracts are research prototypes; do not deploy to a public network or use real credits without independent audit and legal/registry review.
