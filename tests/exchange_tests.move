#[test_only]
module agent007::exchange_tests {
    use sui::coin;
    use sui::clock;
    use sui::test_scenario as ts;
    use sui::sui::SUI;
    use agent007::exchange;

    public struct USDC has drop {}

    const ALICE: address = @0xA;

    #[test]
    fun test_create_pool_and_swap() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(20000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        assert!(exchange::lp_amount(&lp) > 0);

        scenario.next_tx(ALICE);
        let mut p = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        let (ra, rb) = exchange::reserves(&p);
        assert!(ra == 10000 && rb == 20000);

        let out = exchange::swap_a_for_b(
            &mut p,
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            0,
            &clock,
            scenario.ctx(),
        );
        assert!(coin::value(&out) > 0);
        assert!(coin::value(&out) < 2000);
        coin::burn_for_testing(out);

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    fun test_add_remove_liquidity() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp1) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut p = scenario.take_shared<exchange::Pool<SUI, USDC>>();
        let initial_supply = exchange::lp_supply(&p);

        let (lp2, change_a, change_b) = exchange::add_liquidity(
            &mut p,
            coin::mint_for_testing<SUI>(5000, scenario.ctx()),
            coin::mint_for_testing<USDC>(5000, scenario.ctx()),
            0,
            &clock,
            scenario.ctx(),
        );

        assert!(exchange::lp_supply(&p) > initial_supply);
        coin::burn_for_testing(change_a);
        coin::burn_for_testing(change_b);

        let (a_out, b_out) = exchange::remove_liquidity(&mut p, lp2, 0, 0, &clock, scenario.ctx());
        assert!(coin::value(&a_out) > 0 && coin::value(&b_out) > 0);
        coin::burn_for_testing(a_out);
        coin::burn_for_testing(b_out);

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp1);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    fun test_swap_b_for_a() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut p = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        let out = exchange::swap_b_for_a(
            &mut p,
            coin::mint_for_testing<USDC>(500, scenario.ctx()),
            0,
            &clock,
            scenario.ctx(),
        );
        assert!(coin::value(&out) > 0);
        coin::burn_for_testing(out);

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    fun test_lp_split_merge() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, mut lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        let total = exchange::lp_amount(&lp);
        let half = total / 2;

        let split = exchange::split_lp(&mut lp, half, scenario.ctx());
        assert!(exchange::lp_amount(&lp) == total - half);
        assert!(exchange::lp_amount(&split) == half);

        let merged = exchange::merge_lp(lp, split, scenario.ctx());
        assert!(exchange::lp_amount(&merged) == total);

        exchange::destroy_admin(admin);
        exchange::destroy_lp(merged);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = exchange::ESlippage)]
    fun test_slippage_protection() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut p = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        let out = exchange::swap_a_for_b(
            &mut p,
            coin::mint_for_testing<SUI>(100, scenario.ctx()),
            99999,
            &clock,
            scenario.ctx(),
        );
        coin::burn_for_testing(out);

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    // === Additional coverage tests ===

    #[test]
    fun test_oracle_update_with_elapsed_time() {
        let mut scenario = ts::begin(ALICE);
        let mut clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(20000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        // Advance time so oracle accumulator updates
        clock::set_for_testing(&mut clock, 5_000);

        scenario.next_tx(ALICE);
        let mut p = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        // Swap triggers oracle update with elapsed > 0
        let out = exchange::swap_a_for_b(
            &mut p,
            coin::mint_for_testing<SUI>(100, scenario.ctx()),
            0,
            &clock,
            scenario.ctx(),
        );
        coin::burn_for_testing(out);

        // Take snapshot after oracle update
        let snap1 = exchange::snapshot(&p);

        // Advance time again and do another swap to get second snapshot
        clock::set_for_testing(&mut clock, 10_000);
        let out = exchange::swap_b_for_a(
            &mut p,
            coin::mint_for_testing<USDC>(100, scenario.ctx()),
            0,
            &clock,
            scenario.ctx(),
        );
        coin::burn_for_testing(out);
        let snap2 = exchange::snapshot(&p);

        // Compute TWAP
        let (twap_a, twap_b) = exchange::twap(&snap1, &snap2);
        assert!(twap_a > 0);
        assert!(twap_b > 0);

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    fun test_spot_price_and_quotes() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(20000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let p = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        // spot_price_a = rb * PRICE_SCALE / ra = 20000 * 1B / 10000 = 2B
        let price = exchange::spot_price_a(&p);
        assert!(price == 2_000_000_000);

        // quote_swap_a: swap 1000 SUI -> USDC
        let quote_b = exchange::quote_swap_a(&p, 1000);
        assert!(quote_b > 0 && quote_b < 2000);

        // quote_swap_b: swap 1000 USDC -> SUI
        let quote_a = exchange::quote_swap_b(&p, 1000);
        assert!(quote_a > 0 && quote_a < 1000);

        // fee_bps accessor
        assert!(exchange::fee_bps(&p) == 30);

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    fun test_update_fee() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut p = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        exchange::update_fee(&mut p, &admin, 100);
        assert!(exchange::fee_bps(&p) == 100);

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    fun test_add_liquidity_b_limited() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        // Create pool with 1:2 ratio
        let (admin, lp1) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(20000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut p = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        // Provide excess A but limited B → takes b-limited path (optimal_b > in_b)
        let (lp2, change_a, change_b) = exchange::add_liquidity(
            &mut p,
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(5000, scenario.ctx()), // not enough B for 10000 A
            0,
            &clock,
            scenario.ctx(),
        );

        // Should have leftover A, no leftover B
        assert!(coin::value(&change_a) > 0);
        coin::burn_for_testing(change_a);
        coin::burn_for_testing(change_b);

        exchange::destroy_lp(lp2);
        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp1);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = exchange::EFeeTooHigh)]
    fun test_fee_too_high() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            501, // > MAX_FEE_BPS (500)
            &clock,
            scenario.ctx(),
        );

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = exchange::EPoolMismatch)]
    fun test_merge_lp_mismatch() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin1, lp1) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        let (admin2, lp2) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(5000, scenario.ctx()),
            coin::mint_for_testing<USDC>(5000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        // Try to merge LPs from different pools
        let merged = exchange::merge_lp(lp1, lp2, scenario.ctx());
        exchange::destroy_lp(merged);

        exchange::destroy_admin(admin1);
        exchange::destroy_admin(admin2);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = exchange::ESlippage)]
    fun test_swap_b_slippage() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut p = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        let out = exchange::swap_b_for_a(
            &mut p,
            coin::mint_for_testing<USDC>(100, scenario.ctx()),
            99999, // impossibly high min_out
            &clock,
            scenario.ctx(),
        );
        coin::burn_for_testing(out);

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = exchange::EUnauthorized)]
    fun test_update_fee_unauthorized() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        // Create first pool only
        let (admin1, lp1) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut p = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        // Create second pool while holding pool1 to get a foreign admin
        let (admin2, lp2) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(5000, scenario.ctx()),
            coin::mint_for_testing<USDC>(5000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        // Use admin2 (points to pool2) on pool1 → EUnauthorized
        exchange::update_fee(&mut p, &admin2, 100);

        exchange::destroy_admin(admin1);
        exchange::destroy_admin(admin2);
        exchange::destroy_lp(lp1);
        exchange::destroy_lp(lp2);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = exchange::EZeroAmount)]
    fun test_create_pool_zero_amount() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(0, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = exchange::EZeroAmount)]
    fun test_swap_a_zero_amount() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut p = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        let out = exchange::swap_a_for_b(
            &mut p,
            coin::mint_for_testing<SUI>(0, scenario.ctx()),
            0,
            &clock,
            scenario.ctx(),
        );
        coin::burn_for_testing(out);

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = exchange::EZeroAmount)]
    fun test_swap_b_zero_amount() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut p = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        let out = exchange::swap_b_for_a(
            &mut p,
            coin::mint_for_testing<USDC>(0, scenario.ctx()),
            0,
            &clock,
            scenario.ctx(),
        );
        coin::burn_for_testing(out);

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = exchange::ESlippage)]
    fun test_add_liquidity_slippage() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp1) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut p = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        let (lp2, ca, cb) = exchange::add_liquidity(
            &mut p,
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            coin::mint_for_testing<USDC>(1000, scenario.ctx()),
            999999, // impossibly high min_lp
            &clock,
            scenario.ctx(),
        );

        coin::burn_for_testing(ca);
        coin::burn_for_testing(cb);
        exchange::destroy_lp(lp2);
        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp1);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = exchange::ESlippage)]
    fun test_remove_liquidity_slippage() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut p = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        let (a, b) = exchange::remove_liquidity(
            &mut p,
            lp,
            999999, // impossibly high min_a
            0,
            &clock,
            scenario.ctx(),
        );
        coin::burn_for_testing(a);
        coin::burn_for_testing(b);

        exchange::destroy_admin(admin);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = exchange::EFeeTooHigh)]
    fun test_update_fee_too_high() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut p = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        exchange::update_fee(&mut p, &admin, 501); // > MAX_FEE_BPS

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp);
        ts::return_shared(p);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = exchange::EInsufficientLiquidity)]
    fun test_split_lp_invalid() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, mut lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            coin::mint_for_testing<USDC>(10000, scenario.ctx()),
            30,
            &clock,
            scenario.ctx(),
        );

        // Try to split 0 → fails
        let split = exchange::split_lp(&mut lp, 0, scenario.ctx());
        exchange::destroy_lp(split);

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = exchange::EZeroLiquidity)]
    fun test_add_liquidity_zero_lp() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let (admin, lp) = exchange::create_pool<SUI, USDC>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            coin::mint_for_testing<USDC>(1000, scenario.ctx()),
            0,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut pool = scenario.take_shared<exchange::Pool<SUI, USDC>>();

        // Swap heavily to skew reserves: ra >> lp_supply
        let c = exchange::swap_a_for_b(&mut pool, coin::mint_for_testing<SUI>(9_999_000, scenario.ctx()), 0, &clock, scenario.ctx());
        coin::burn_for_testing(c);

        // Tiny add_liquidity: lp rounds to 0 → EZeroLiquidity
        let (lp2, rem_a, rem_b) = exchange::add_liquidity(
            &mut pool,
            coin::mint_for_testing<SUI>(1, scenario.ctx()),
            coin::mint_for_testing<USDC>(1, scenario.ctx()),
            0,
            &clock,
            scenario.ctx(),
        );
        exchange::destroy_lp(lp2);
        coin::burn_for_testing(rem_a);
        coin::burn_for_testing(rem_b);

        exchange::destroy_admin(admin);
        exchange::destroy_lp(lp);
        ts::return_shared(pool);
        clock::destroy_for_testing(clock);
        scenario.end();
    }
}
