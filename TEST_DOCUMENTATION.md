# Flow Credit Market Test Documentation

This document provides human-readable descriptions of all test files in the Flow Credit Market project. The documentation is designed to enable recreating equivalent tests on another system.

---

## Table of Contents

### Core Flow Credit Market Tests (`cadence/tests/`)
1. [test_helpers.cdc](#test_helperscdc)
2. [cap_test.cdc](#cap_testcdc)
3. [flowcreditmarketmath_pow_test.cdc](#flowcreditmarketmath_pow_testcdc)
4. [MockDexSwapper_quote_test.cdc](#mockdexswapper_quote_testcdc)
5. [pool_creation_workflow_test.cdc](#pool_creation_workflow_testcdc)
6. [reserve_withdrawal_test.cdc](#reserve_withdrawal_testcdc)
7. [liquidation_phase2_dex_test.cdc](#liquidation_phase2_dex_testcdc)
8. [deposit_capacity_test.cdc](#deposit_capacity_testcdc)
9. [governance_parameters_test.cdc](#governance_parameters_testcdc)
10. [insurance_collection_test.cdc](#insurance_collection_testcdc)
11. [insurance_collection_formula_test.cdc](#insurance_collection_formula_testcdc)
12. [insurance_swapper_test.cdc](#insurance_swapper_testcdc)
13. [insurance_rate_test.cdc](#insurance_rate_testcdc)
14. [interest_curve_test.cdc](#interest_curve_testcdc)
15. [interest_curve_advanced_test.cdc](#interest_curve_advanced_testcdc)
16. [interest_accrual_integration_test.cdc](#interest_accrual_integration_testcdc)
17. [rebalance_overcollateralised_test.cdc](#rebalance_overcollateralised_testcdc)
18. [rebalance_undercollateralised_test.cdc](#rebalance_undercollateralised_testcdc)
19. [position_lifecycle_happy_test.cdc](#position_lifecycle_happy_testcdc)
20. [platform_integration_test.cdc](#platform_integration_testcdc)
21. [token_governance_addition_test.cdc](#token_governance_addition_testcdc)
22. [stability_collection_test.cdc](#stability_collection_testcdc)
23. [stability_collection_formula_test.cdc](#stability_collection_formula_testcdc)
24. [stability_fee_rate_test.cdc](#stability_fee_rate_testcdc)
25. [withdraw_stability_funds_test.cdc](#withdraw_stability_funds_testcdc)
26. [zero_debt_withdrawal_test.cdc](#zero_debt_withdrawal_testcdc)
27. [funds_available_above_target_health_test.cdc](#funds_available_above_target_health_testcdc)
28. [funds_required_for_target_health_test.cdc](#funds_required_for_target_health_testcdc)
29. [insolvency_redemption_test.cdc](#insolvency_redemption_testcdc)
30. [auto_borrow_behavior_test.cdc](#auto_borrow_behavior_testcdc)
31. [phase0_pure_math_test.cdc](#phase0_pure_math_testcdc)
32. [liquidation_phase1_test.cdc](#liquidation_phase1_testcdc)
33. [update_interest_rate_test.cdc](#update_interest_rate_testcdc)

### FlowActions Tests (`FlowActions/cadence/tests/`)
34. [SwapConnectorsSequentialSwapper_test.cdc](#swapconnectorssequentialswapper_testcdc)
35. [ERC4626SinkConnectors_test.cdc](#erc4626sinkconnectors_testcdc)
36. [ERC4626PriceOracles_test.cdc](#erc4626priceoracles_testcdc)
37. [IncrementFiSwapConnectors_test.cdc](#incrementfiswapconnectors_testcdc)
38. [UniswapV2SwapConnectors_test.cdc](#uniswapv2swapconnectors_testcdc)
39. [EVMTokenConnectors_test.cdc](#evmtokenconnectors_testcdc)
40. [BandOracleConnectors_test.cdc](#bandoracleconnectors_testcdc)
41. [EVMNativeFLOWConnectors_test.cdc](#evmnativeflowconnectors_testcdc)
42. [UniswapV3SwapConnectors_test.cdc](#uniswapv3swapconnectors_testcdc)
43. [IncrementFiStakingConnectors_test.cdc](#incrementfistakingconnectors_testcdc)
44. [AutoBalancer_test.cdc](#autobalancer_testcdc)
45. [ERC4626SwapConnectors_test.cdc](#erc4626swapconnectors_testcdc)
46. [IncrementFiPoolLiquidityConnectors_test.cdc](#incrementfipoollidityconnectors_testcdc)
47. [FungibleTokenConnectors_test.cdc](#fungibletokenconnectors_testcdc)
48. [IncrementFiIntegration_test.cdc](#incrementfiintegration_testcdc)

---

## Key Constants and Configuration

These values are used throughout the tests:

```
secondsInYear = 31,557,600 (365.25 days)
secondsInDay = 86,400
defaultUFixVariance = 0.00000001

Health Factor Thresholds:
- minHealth = 1.1 (triggers auto-repay rebalance)
- targetHealth = 1.3 (rebalance target)
- maxHealth = 1.5 (triggers auto-borrow rebalance)
- ceilingHealth = UFix128.max (maximum possible)

Default Tokens:
- defaultTokenIdentifier = Type<@MOET.Vault>().identifier (primary lending token)
- flowTokenIdentifier = Type<@FlowToken.Vault>().identifier (collateral token)

Interest Model Defaults:
- Default stability fee rate = 0.05 (5%)
- Default insurance rate = varies by test
```

---

## Core Flow Credit Market Tests

### test_helpers.cdc

**Purpose**: Shared helper functions and constants for all Flow Credit Market tests.

**Key Helper Functions**:

| Function | Description |
|----------|-------------|
| `deployContracts()` | Deploys all required contracts (MockOracle, MOET, FlowCreditMarket, FCMPool, etc.) |
| `createAndStorePool(signer, tokenIdentifier, beFailed)` | Creates and stores a new lending pool |
| `addSupportedTokenZeroRateCurve(...)` | Adds token support with zero interest rate (FixedRateInterestCurve at 0%) |
| `addSupportedTokenKinkCurve(...)` | Adds token support with KinkInterestCurve (utilization-dependent rates) |
| `setMockOraclePrice(signer, tokenIdentifier, price)` | Sets token price in MockOracle |
| `createWrappedPosition(signer, amount, vaultPath, pushToDrawDownSink)` | Creates a position with deposit |
| `borrowFromPosition(signer, amount, tokenIdentifier, recipientPath)` | Borrows from a position |
| `rebalancePosition(signer, tokenIdentifier)` | Triggers position rebalance |
| `collectInsurance(signer, tokenIdentifier)` | Collects insurance fees |
| `collectStability(signer, tokenIdentifier)` | Collects stability fees |
| `withdrawStabilityFund(signer, tokenIdentifier, amount, recipient, path)` | Withdraws from stability fund |
| `setStabilityFeeRate(signer, tokenIdentifier, rate)` | Sets stability fee rate (governance) |
| `setInsuranceRate(signer, tokenIdentifier, rate)` | Sets insurance rate (governance) |
| `setInterestCurveFixed(signer, tokenIdentifier, yearlyRate)` | Sets fixed interest rate curve |
| `getHealthFactor(address, tokenIdentifier)` | Returns position health factor |
| `getStabilityFundBalance(tokenIdentifier)` | Returns stability fund balance |
| `getInsuranceFundBalance(tokenIdentifier)` | Returns insurance fund balance |

**Test Account Setup**:
- Protocol account at `0x0000000000000007` has governance privileges
- Test accounts created via `Test.createAccount()`
- Mock oracle deployed for price feeds

---

### cap_test.cdc

**Purpose**: Tests pool capability management and position creation permissions.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_position_creation_without_EParticipant_fails` | Attempts to create position without proper entitlement | Transaction fails with missing entitlement error |
| `test_position_creation_with_EParticipant_succeeds` | Creates position with proper EParticipant entitlement | Position created successfully |
| `test_capability_publish_claim_workflow` | Tests capability publish and claim mechanism | Capability can be published, claimed, and used |

**Setup Requirements**:
- Deploy contracts
- Create pool with default token
- Grant/revoke capabilities as needed

---

### flowcreditmarketmath_pow_test.cdc

**Purpose**: Tests the math library power function used for interest calculations.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_pow_zero_exp_returns_one` | Any base raised to power 0 | Returns 1.0 |
| `test_pow_one_base_returns_one` | 1 raised to any power | Returns 1.0 |
| `test_pow_matches_naive_multiplication_small_exponents` | Compares pow() to manual multiplication | Results match within tolerance |
| `test_pow_large_exponent` | Tests large exponents (e.g., seconds in year) | Correct compound interest calculation |

**Key Formula**:
```
For per-second compounding:
finalBalance = initialBalance * (1 + perSecondRate)^seconds
```

---

### MockDexSwapper_quote_test.cdc

**Purpose**: Tests DEX swapper quote calculations for liquidation.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_quote_exact_input` | Quote for exact input amount | Returns expected output based on ratio |
| `test_quote_exact_output` | Quote for exact output amount | Returns required input amount |
| `test_quote_with_fees` | Quote including swap fees | Fee is deducted from output |

**MockDexSwapper Configuration**:
- Configurable price ratio between tokens
- Simulates AMM-style quotes

---

### pool_creation_workflow_test.cdc

**Purpose**: Tests pool creation and initial state verification.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testPoolCreationSucceeds` | Creates pool and verifies state | Pool exists, reserve is 0, correct token type |
| `test_pool_duplicate_creation_fails` | Attempts to create duplicate pool | Transaction fails |

**Verification Points**:
- Pool existence check returns true
- Initial reserve balance is 0
- Pool accepts correct token type

---

### reserve_withdrawal_test.cdc

**Purpose**: Tests governance withdrawal of protocol reserves.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_withdraw_reserve_without_governance_fails` | Non-governance attempts withdrawal | Transaction fails with missing entitlement |
| `test_withdraw_reserve_with_governance_succeeds` | Governance withdraws reserve | Reserve transferred to recipient |
| `test_withdraw_reserve_exceeds_balance_fails` | Withdraws more than available | Transaction fails with insufficient balance |

**Setup**:
- Create pool
- Generate reserve through interest spread
- Test withdrawal with various accounts

---

### liquidation_phase2_dex_test.cdc

**Purpose**: Tests DEX-based liquidation (Phase 2) for underwater positions.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_dex_liquidation_restores_health` | Liquidates via DEX when keeper liquidation insufficient | Health factor restored to ~1.05 target |
| `test_dex_liquidation_swaps_correctly` | Verifies DEX swap execution | Correct amounts swapped |

**Scenario Setup**:
1. Create position with collateral
2. Borrow against collateral
3. Drop collateral price to make position unhealthy
4. Execute DEX liquidation
5. Verify health restored

**Key Values**:
- Post-liquidation target health: ~1.05
- Uses MockDexSwapper for deterministic testing

---

### deposit_capacity_test.cdc

**Purpose**: Tests deposit capacity system with consumption and regeneration.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_deposit_capacity_consumption` | Deposits reduce available capacity | Capacity decreases by deposit amount |
| `test_per_user_deposit_limits` | Per-user limit = cap × depositLimitFraction | User cannot exceed their limit |
| `test_capacity_regeneration` | Capacity regenerates hourly | Cap increases by depositRate per hour |
| `test_user_usage_reset_on_regeneration` | User usage resets after regeneration | User can deposit again after reset |
| `test_multiple_hours_regeneration` | Multiple hours accumulate | Capacity increases proportionally |

**Configuration Parameters**:
- `depositCapacityCap`: Maximum capacity
- `depositRate`: Hourly regeneration rate
- `depositLimitFraction`: Per-user limit as fraction of cap

**Formula**:
```
userLimit = depositCapacityCap × depositLimitFraction
newCapacity = min(depositCapacityCap, currentCapacity + depositRate × hoursPassed)
```

---

### governance_parameters_test.cdc

**Purpose**: Tests governance parameter setting and validation.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_set_collateral_factor` | Sets collateral factor | Factor updated, event emitted |
| `test_set_borrow_factor` | Sets borrow factor | Factor updated |
| `test_invalid_collateral_factor_fails` | Sets factor > 1.0 | Transaction fails |
| `test_non_governance_cannot_set_params` | Non-governance attempts update | Transaction fails |

**Governance Parameters**:
- Collateral factor (0 to 1.0): How much collateral value counts
- Borrow factor (>= 1.0): Multiplier on borrow value

---

### insurance_collection_test.cdc

**Purpose**: Tests insurance fee collection edge cases.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_no_insurance_rate_no_collection` | Collect with no rate configured | No insurance collected |
| `test_zero_debit_balance_no_collection` | Collect with zero debt | No insurance collected |
| `test_partial_reserves_collects_available` | Reserves less than owed | Collects only available amount |
| `test_tiny_amount_rounds_to_zero` | Very small insurance amount | Rounds to zero, no collection |
| `test_full_success_flow` | Normal collection scenario | Correct amount collected |
| `test_multiple_token_types_independent` | Multiple tokens with insurance | Each collected independently |

**Setup**:
1. Create pool with insurance rate configured
2. Create borrowing positions
3. Advance time to accrue interest
4. Call collectInsurance

---

### insurance_collection_formula_test.cdc

**Purpose**: Verifies exact insurance collection formula.

**Formula**:
```
For FixedRateInterestCurve:
  creditRate = debitRate × (1 - insuranceRate - stabilityFeeRate)
  insuranceAmount = debitInterest × insuranceRate

For other curves (reserve factor model):
  insuranceAmount = debitIncome × insuranceRate
  creditYearly = (debitIncome - insuranceAmount - stabilityAmount) / creditBalance
```

**Tests**:

| Test | Description | Verification |
|------|-------------|--------------|
| `test_insurance_formula_fixed_curve` | Fixed rate curve insurance | Matches expected formula |
| `test_insurance_formula_kink_curve` | Kink curve insurance | Uses reserve factor model |
| `test_insurance_after_one_year` | Full year accrual | ~10% of interest with 10% rate |

---

### insurance_swapper_test.cdc

**Purpose**: Tests insurance swapper configuration for liquidation.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_set_insurance_swapper` | Sets swapper configuration | Swapper stored correctly |
| `test_insurance_swapper_exists` | Checks swapper existence | Returns true after setting |
| `test_clear_insurance_swapper` | Removes swapper | Existence check returns false |

---

### insurance_rate_test.cdc

**Purpose**: Tests insurance rate governance with validation.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_set_insurance_rate_without_governance_fails` | Non-governance sets rate | Transaction fails |
| `test_set_insurance_rate_with_governance_succeeds` | Governance sets rate | Rate updated |
| `test_set_insurance_rate_requires_swapper_first` | Set rate without swapper | Transaction fails |
| `test_insurance_rate_must_be_in_range` | Rate >= 1.0 | Transaction fails with validation error |
| `test_combined_rates_must_be_under_one` | insurance + stability >= 1.0 | Transaction fails |

**Constraints**:
- `insuranceRate` must be in range [0, 1)
- `insuranceRate + stabilityFeeRate` must be < 1.0
- Insurance swapper must be set before rate

---

### interest_curve_test.cdc

**Purpose**: Tests interest curve implementations.

**FixedRateInterestCurve Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_fixed_curve_returns_constant_rate` | Rate at 0% utilization | Returns configured rate |
| `test_fixed_curve_ignores_utilization` | Rate at 100% utilization | Same rate as 0% |

**KinkInterestCurve Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_kink_curve_below_optimal` | Utilization < optimal | Rate = baseRate + slope1 × (util/optimal) |
| `test_kink_curve_at_optimal` | Utilization = optimal | Rate = baseRate + slope1 |
| `test_kink_curve_above_optimal` | Utilization > optimal | Rate increases steeply with slope2 |

**KinkInterestCurve Parameters**:
```
- baseRate: Rate at 0% utilization
- optimalUtilization: Kink point (typically 80%)
- slope1: Rate increase below kink
- slope2: Steeper rate increase above kink (slope2 >= slope1)
- maxRate: Cap at 400% APY
```

**Precondition Tests**:

| Test | Description | Expected Error |
|------|-------------|----------------|
| `test_kink_optimal_must_be_1_to_99` | optimal = 0 or 100 | Validation fails |
| `test_kink_slope2_must_be_gte_slope1` | slope2 < slope1 | Validation fails |
| `test_kink_max_rate_cannot_exceed_400` | maxRate > 4.0 | Validation fails |

---

### interest_curve_advanced_test.cdc

**Purpose**: Tests interest rate changes during active borrowing periods.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_multi_phase_interest_accrual` | 3 phases with different rates | Growth ratios proportional to rates |
| `test_one_year_compounding` | Full year at 10% APY | ~10.52% effective rate (per-second compounding) |
| `test_rapid_curve_changes` | Frequent rate changes | No double-counting, smooth transition |
| `test_credit_rate_tracks_curve` | Credit rate follows debit rate | creditRate = debitRate × (1 - protocolFeeRate) |

**Multi-Phase Test Structure**:
```
Phase 1: 5% APY for secondsInYear/3
Phase 2: 15% APY for secondsInYear/3
Phase 3: 10% APY for secondsInYear/3

Verify: Growth ratios match rate ratios (5:15:10 = 1:3:2)
```

---

### interest_accrual_integration_test.cdc

**Purpose**: End-to-end interest accrual tests with real positions.

**Tests**:

| Test | Description | Verification |
|------|-------------|--------------|
| `test_moet_debit_accrues` | Borrower's MOET debt grows | Health factor decreases over time |
| `test_moet_credit_accrues` | LP's MOET balance grows | Credit balance increases |
| `test_flow_debit_accrues_kink_curve` | FLOW debt with kink curve | Rate depends on utilization |
| `test_flow_credit_accrues` | FLOW credit with insurance | Credit = debit - insurance spread |
| `test_insurance_deduction` | 10% debit, 1% insurance | ~1% spread between debit/credit |
| `test_combined_scenario_four_positions` | 4 positions, all interest types | Each accrues correctly |

**Combined Scenario Setup**:
```
Position 1: MOET LP (credit)
Position 2: MOET borrower (debit)
Position 3: FLOW LP (credit)
Position 4: FLOW borrower (debit)
```

---

### rebalance_overcollateralised_test.cdc

**Purpose**: Tests automatic borrowing when position exceeds maxHealth.

**Scenario**:
```
1. Create position with collateral
2. Borrow to targetHealth (1.3)
3. Increase collateral price → health > maxHealth (1.5)
4. Call rebalance
5. Position auto-borrows to return to targetHealth (1.3)
```

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_rebalance_draws_down_excess` | Health > 1.5 → rebalance | Borrows to reach 1.3 health |
| `test_drawn_down_funds_sent_to_sink` | Auto-borrowed funds destination | Sent to configured drawdown sink |

---

### rebalance_undercollateralised_test.cdc

**Purpose**: Tests automatic repayment when position drops below minHealth.

**Scenario**:
```
1. Create position with collateral
2. Borrow to targetHealth (1.3)
3. Decrease collateral price → health < minHealth (1.1)
4. Call rebalance
5. Position auto-repays using topUpSource funds
```

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_rebalance_repays_from_source` | Health < 1.1 → rebalance | Repays to reach 1.3 health |
| `test_insufficient_top_up_source` | Source has insufficient funds | Repays available amount only |

---

### position_lifecycle_happy_test.cdc

**Purpose**: Tests complete position lifecycle from open to close.

**Lifecycle Steps**:
```
1. Create position with FLOW collateral
2. Auto-borrow MOET (pushToDrawDownSink: true)
3. Receive MOET in drawdown sink
4. Repay MOET debt
5. Close position
6. Receive FLOW collateral back
```

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_full_lifecycle` | Complete open → close | All steps succeed |
| `test_borrowed_amount_received` | Verify auto-borrow destination | MOET received in configured sink |
| `test_collateral_returned_on_close` | Close position | Full collateral returned |

---

### liquidation_phase1_test.cdc

**Purpose**: Tests keeper-based liquidation mechanics (Phase 1).

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_quote_liquidation` | Get liquidation quote | Returns (collateralAmount, debtRepaid) |
| `test_execute_liquidation` | Execute liquidation | Health restored to ~1.05 |
| `test_insolvency_case` | HF < 1.0 after full liquidation | Position marked insolvent |
| `test_multi_liquidation_sequence` | Multiple partial liquidations | Each improves health incrementally |
| `test_overpay_attempt` | Pay more than quoted | Excess returned to liquidator |
| `test_slippage_protection` | Max/min bounds on swap | Transaction respects bounds |
| `test_healthy_position_zero_quote` | Quote healthy position | Returns zero quote |

**Liquidation Quote Parameters**:
```
- tokenTypeIdentifier: Token being liquidated
- positionAddress: Owner of underwater position
- maxRepayAmount: Maximum debt liquidator will repay
- minCollateralAmount: Minimum collateral liquidator accepts
```

**Post-Liquidation Target**: Health factor ~1.05

---

### stability_fee_rate_test.cdc

**Purpose**: Tests stability fee rate governance.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_set_stability_fee_rate_without_EGovernance_entitlement` | Non-governance sets rate | Transaction fails |
| `test_set_stability_fee_rate_with_EGovernance_entitlement` | Governance sets rate | Rate updated from 5% to 1% |
| `test_set_stability_fee_rate_greater_than_one_fails` | Rate = 1.01 | Fails: "rate must be in range [0, 1)" |
| `test_set_stability_fee_rate_less_than_zero_fails` | Negative rate | Fails: invalid UFix64 |
| `test_set_stability_fee_rate_invalid_token_type_fails` | Unsupported token | Fails: "Unsupported token type" |
| `test_get_stability_fee_rate_invalid_token_type` | Query unsupported | Returns nil |
| `test_set_stability_fee_rate_emits_event` | Successful update | StabilityFeeRateUpdated event emitted |

---

### stability_collection_test.cdc

**Purpose**: Tests stability fee collection edge cases.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_zero_debit_no_collection` | No debt in pool | No stability collected |
| `test_partial_reserves_collects_available` | Reserves < owed | Collects available only |
| `test_full_collection` | Normal scenario | Correct amount collected |
| `test_collection_after_time_advance` | Collect after year | Stability = interest × rate |

---

### stability_collection_formula_test.cdc

**Purpose**: Verifies exact stability fee formula.

**Formula**:
```
stabilityAmount = interestIncome × stabilityFeeRate

where:
  interestIncome = debitBalance × debitRate × time
```

**Tests**:

| Test | Description | Verification |
|------|-------------|--------------|
| `test_stability_formula` | Calculate stability over 1 year | Matches (debit × 0.1) × 0.05 |

---

### withdraw_stability_funds_test.cdc

**Purpose**: Tests stability fund withdrawal by governance.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_withdrawStabilityFund_fails_noFundExists` | Withdraw from non-existent fund | Fails: "No stability fund exists" |
| `test_withdrawStabilityFund_fails_zeroAmount` | Withdraw zero | Fails: "must be positive" |
| `test_withdrawStabilityFund_fails_insufficientBalance` | Withdraw more than available | Fails: "Insufficient stability fund balance" |
| `test_withdrawStabilityFund_success_partialAmount` | Withdraw half | Fund reduced, recipient receives tokens |
| `test_withdrawStabilityFund_success_fullAmount` | Withdraw all | Fund empty, StabilityFundWithdrawn event |
| `test_withdrawStabilityFund_multipleWithdrawals` | Sequential withdrawals | Each reduces fund correctly |
| `test_withdrawStabilityFund_afterAdditionalCollection` | Withdraw, collect more, withdraw | Both withdrawals succeed |

**Setup Helper** `setupStabilityFundWithBalance()`:
1. LP deposits MOET (credit balance)
2. Borrower deposits FLOW, borrows MOET (debit balance)
3. Set interest rate to 10% APY
4. Set stability fee rate to 10%
5. Advance time 1 year
6. Collect stability fees

---

### zero_debt_withdrawal_test.cdc

**Purpose**: Tests withdrawal behavior when position has no debt.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_withdraw_full_collateral_no_debt` | Withdraw all with no debt | Full withdrawal succeeds |
| `test_partial_withdrawal_no_debt` | Withdraw part with no debt | Partial withdrawal succeeds |

---

### funds_available_above_target_health_test.cdc

**Purpose**: Tests calculation of funds available for withdrawal above target health.

**Formula**:
```
availableFunds = collateralValue - (debtValue × targetHealth / collateralFactor)
```

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_funds_available_calculation` | Calculate available funds | Matches formula |
| `test_no_funds_available_at_target` | Position at exactly target health | Returns 0 |
| `test_funds_available_with_debt` | Position above target with debt | Returns correct amount |

---

### funds_required_for_target_health_test.cdc

**Purpose**: Tests calculation of funds needed to reach target health.

**Formula**:
```
fundsRequired = (debtValue × targetHealth / collateralFactor) - collateralValue
```

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_funds_required_below_target` | Position below target | Returns positive amount |
| `test_no_funds_required_above_target` | Position above target | Returns 0 |

---

### insolvency_redemption_test.cdc

**Purpose**: Tests insolvency handling and redemption process.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_position_becomes_insolvent` | HF drops below 1.0 | Position marked insolvent |
| `test_redemption_process` | Redeem from insurance fund | Partial recovery for LPs |

---

### auto_borrow_behavior_test.cdc

**Purpose**: Tests auto-borrow behavior during position creation.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_auto_borrow_on_create` | Create with pushToDrawDownSink=true | Borrows to target health |
| `test_no_auto_borrow_flag_false` | Create with pushToDrawDownSink=false | No auto-borrow |

---

### phase0_pure_math_test.cdc

**Purpose**: Tests pure math/health factor calculations without state.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_health_factor_calculation` | HF = collateral × CF / debt | Matches expected value |
| `test_liquidation_amount_calculation` | Amount to reach target health | Correct calculation |

---

### update_interest_rate_test.cdc

**Purpose**: Tests interest rate update mechanics for different curve types.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_FixedRateInterestCurve_uses_spread_model` | Fixed curve credit rate | creditRate = debitRate × (1 - protocolFeeRate) |
| `test_KinkCurve_uses_reserve_factor_model` | Kink curve credit rate | Credit from utilization-weighted distribution |
| `test_KinkCurve_zero_credit_rate_when_no_borrowing` | No debt, kink curve | Credit rate = 1.0 (identity) |

**Spread Model (FixedRateInterestCurve)**:
```
protocolFeeRate = insuranceRate + stabilityFeeRate
creditRate = debitRate × (1 - protocolFeeRate)
```

**Reserve Factor Model (Other Curves)**:
```
debitIncome = debitBalance × debitRate
protocolFeeAmount = debitIncome × protocolFeeRate
creditYearly = (debitIncome - protocolFeeAmount) / creditBalance
```

---

## FlowActions Tests

### SwapConnectorsSequentialSwapper_test.cdc

**Purpose**: Tests sequential token swapping through multiple pools.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testConnectorMockSwapSucceeds` | Swap A→B→C forward | Output = input × ratio1 × ratio2 |
| `testConnectorMockSwapBackSucceeds` | Swap C→B→A backward | Output = input / ratio2 / ratio1 |

**Configuration**:
```
mockSwapperConfigs = [
  {inVault: TokenA, outVault: TokenB, priceRatio: 0.5},
  {inVault: TokenB, outVault: TokenC, priceRatio: 0.5}
]
```

---

### ERC4626SinkConnectors_test.cdc

**Purpose**: Tests ERC4626 vault deposit functionality via sink pattern.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testDepositToERC4626ViaSinkSucceeds` | Deposit underlying to vault | Shares increase in COA |

**Setup**:
1. Deploy More Vaults (ERC4626 implementation)
2. Onboard to VM bridge
3. Mint underlying tokens
4. Bridge to Cadence
5. Deposit via sink

---

### ERC4626PriceOracles_test.cdc

**Purpose**: Tests ERC4626 share price oracle.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testSetupSuccess` | Query share price | Returns correct price (assets/shares) |

**Price Calculation**:
```
For initial deposit with decimals offset:
  assets = 1e18 (1000 tokens at 18 decimals)
  shares = 1e20 (1000 tokens at 20 decimals with offset 2)
  price = assets/shares = 1.0 (after accounting for decimals)
```

---

### IncrementFiSwapConnectors_test.cdc

**Purpose**: Tests IncrementFi DEX swap adapters.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testAdapterGetAmountsInSucceeds` | Quote required input for output | Returns correct in amount |
| `testAdapterGetAmountsOutSucceeds` | Quote output for input | Returns correct out amount |

**Setup**:
1. Deploy IncrementFi dependencies
2. Create swap pair (TokenA/TokenB)
3. Add liquidity (100 TokenA, 200 TokenB)

---

### UniswapV2SwapConnectors_test.cdc

**Purpose**: Tests Uniswap V2 style swap connector deployment.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testSetupSucceeds` | Deploy connector | Deployment succeeds |

**Setup**: Deploys UniswapV2 router to EVM

---

### EVMTokenConnectors_test.cdc

**Purpose**: Tests EVM token sink/source for bridging.

**Sink Tests** (Cadence → EVM):

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testSinkDepositFlowAsWFLOWSucceeds` | Deposit FLOW to EVM | WFLOW balance increases |
| `testSinkDepositFlowAsWFLOWWithMaxSucceeds` | Deposit with max limit | Only deposits up to max |
| `testSinkDepositTokenASucceeds` | Deposit bridged token | ERC20 balance increases |

**Source Tests** (EVM → Cadence):

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testSourceWithdrawWFLOWAsFlowSucceeds` | Withdraw WFLOW as FLOW | Cadence balance increases |
| `testSourceWithdrawWFLOWAsFlowWithMinSucceeds` | Withdraw with min reserve | Leaves minimum in EVM |
| `testSourceWithdrawTokenASucceeds` | Withdraw bridged token | Cadence balance increases |

---

### BandOracleConnectors_test.cdc

**Purpose**: Tests Band Protocol oracle connector deployment.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testSetupSuccess` | Deploy connector | Deployment succeeds |

---

### EVMNativeFLOWConnectors_test.cdc

**Purpose**: Tests native FLOW (not WFLOW) EVM deposits/withdrawals.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testSinkDepositSucceeds` | Deposit FLOW to COA | EVM balance increases |
| `testSinkDepositWithMaxSucceeds` | Deposit with max | Deposits up to max |
| `testSourceWithdrawSucceeds` | Withdraw from COA | Cadence balance increases |
| `testSourceWithdrawWithMinSucceeds` | Withdraw with min reserve | Leaves minimum |

---

### UniswapV3SwapConnectors_test.cdc

**Purpose**: Tests Uniswap V3 swap connector deployment.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testSetupSucceeds` | Deploy connector | Deployment succeeds |

---

### IncrementFiStakingConnectors_test.cdc

**Purpose**: Tests IncrementFi staking pool sink/source connectors.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testSink` | Deposit to staking pool | TokenStaked event with correct amount |
| `testSource` | Withdraw rewards | RewardClaimed event with accrued rewards |
| `testSinkAtCapacityLimit` | Deposit at pool limit | Full amount staked |
| `testSinkMultipleUsers` | Two users stake | Both can stake independently |
| `testSinkWithUserAtCapacityLimit` | User already at limit stakes more | Second deposit deposits 0 |
| `testMinimumCapacityCalculation` | Partial stake, check remaining | Capacity correctly tracked |
| `testSourceAvailableCalculation` | Withdraw twice | Second withdrawal returns empty |

**Staking Pool Configuration**:
```
rewardPerSession = 1.0 (token/session)
sessionInterval = 1.0 second
limitAmount = 1,000,000 tokens
```

---

### AutoBalancer_test.cdc

**Purpose**: Tests automatic portfolio rebalancing based on price thresholds.

**Setup Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_SetupAutoBalancerSucceeds` | Create auto-balancer | CreatedAutoBalancer event |
| `test_SetRebalanceSinkSucceeds` | Configure surplus sink | Sink set |
| `test_SetRebalanceSourceSucceeds` | Configure deficit source | Source set |

**Rebalance Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_ForceRebalanceToSinkSucceeds` | Price up 25%, force rebalance | Excess sent to sink |
| `test_UnforcedRebalanceToSinkSucceeds` | Price up, threshold exceeded | Auto-rebalances |
| `test_ForceRebalanceFromSourceSucceeds` | Price down 25%, force rebalance | Pulls from source |
| `test_UnforcedRebalanceFromSourceSucceeds` | Price down, threshold exceeded | Auto-rebalances |

**Recurring Rebalance Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `test_RecurringRebalanceToSinkSucceeds` | Scheduled rebalance on surplus | Executes automatically |
| `test_RecurringRebalanceFromSourceSucceeds` | Scheduled rebalance on deficit | Executes automatically |
| `test_AttemptToSetRecurringConfigForDifferentAutoBalancerFails` | Copy config to attacker | Transaction fails |

**Configuration**:
```
lowerThreshold = 0.9 (triggers source pull when value < 90% of target)
upperThreshold = 1.1 (triggers sink push when value > 110% of target)
tokenBStartPrice = 2.0 TokenA per TokenB
```

---

### ERC4626SwapConnectors_test.cdc

**Purpose**: Tests ERC4626 vault share/asset swaps.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testSwapAssetsInForSharesSucceeds` | Swap assets for exact shares | Shares minted correctly |
| `testSwapAssetsForSharesOutSucceeds` | Swap for exact share amount | Correct assets consumed |

---

### IncrementFiPoolLiquidityConnectors_test.cdc

**Purpose**: Tests IncrementFi AMM liquidity zapping (single-sided entry/exit).

**Swap Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testEstimateAndSwapStable` | TokenA → LP (stable) | Quote matches execution |
| `testEstimateAndSwapBackStable` | LP → TokenA (stable) | Quote matches execution |
| `testEstimateAndSwapVolatile` | TokenA → LP (volatile) | Quote matches execution |
| `testEstimateAndSwapBackVolatile` | LP → TokenA (volatile) | Quote matches execution |

**Quote Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testZeroQuoteOutDoesNotPanic` | Quote 0 amount | Returns 0 without panic |
| `testEstimateWithQuoteInAndSwapStable` | quoteIn then swap | Output >= expected - tolerance |
| `testEstimateWithQuoteInUnachievableStable` | Quote impossible amount | Returns 0 |

**Pool Configuration**:
```
Stable pool: 123 TokenA / 345 TokenB
Volatile pool: 901 TokenA / 678 TokenB
estimationTolerance = 0.1%
```

---

### FungibleTokenConnectors_test.cdc

**Purpose**: Tests basic fungible token sink/source creation.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testSink` | Create vault sink | Sink saved at specified path |

---

### IncrementFiIntegration_test.cdc

**Purpose**: Integration test combining IncrementFi staking with LP rewards restaking.

**Tests**:

| Test | Description | Expected Behavior |
|------|-------------|-------------------|
| `testRestakeRewards` | Stake LP, earn rewards, restake | TokenStaked event shows restaked amount |

**Workflow**:
1. Create swap pair (TokenA/TokenB, stable mode)
2. Add liquidity to get LP tokens
3. Create staking pool for LP tokens with TokenA rewards
4. Stake LP tokens
5. Advance time to accrue rewards
6. Restake rewards back into LP position

---

## Writing New Tests

### Test Structure Template

```cadence
import Test
import BlockchainHelpers
import "test_helpers.cdc"
import "FlowCreditMarket"
import "FCMPool"
// ... other imports

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) var snapshot: UInt64 = 0

access(all) fun setup() {
    deployContracts()
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)

    // Additional setup...

    snapshot = getCurrentBlockHeight()
}

access(all) fun beforeEach() {
    Test.reset(to: snapshot)
}

access(all) fun test_scenario_description() {
    // Arrange
    let user = Test.createAccount()
    setupMoetVault(user, beFailed: false)

    // Act
    let result = someTransaction(signer: user, ...)

    // Assert
    Test.expect(result, Test.beSucceeded())
    Test.assertEqual(expected, actual)
}
```

### Common Test Patterns

**Testing Transaction Failure**:
```cadence
let result = someTransaction(...)
Test.expect(result, Test.beFailed())
Test.assertError(result, errorMessage: "Expected error message")
```

**Testing Events**:
```cadence
let events = Test.eventsOfType(Type<FCMPool.SomeEvent>())
Test.assert(events.length > 0, message: "Event should be emitted")
let event = events[events.length - 1] as! FCMPool.SomeEvent
Test.assertEqual(expectedValue, event.someField)
```

**Time Advancement**:
```cadence
Test.moveTime(by: secondsInYear)  // Advance by 1 year
Test.commitBlock()  // Commit to process pending operations
```

**Creating Positions**:
```cadence
// LP position (credit only)
createWrappedPosition(signer: lp, amount: 1000.0, vaultStoragePath: MOET.VaultStoragePath, pushToDrawDownSink: false)

// Borrower position (auto-borrow)
createWrappedPosition(signer: borrower, amount: 100.0, vaultStoragePath: flowVaultStoragePath, pushToDrawDownSink: true)
```
