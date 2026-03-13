#[test_only]
module agent007::war_chest_tests {
    use sui::coin;
    use sui::clock;
    use sui::test_scenario as ts;
    use sui::sui::SUI;
    use agent007::war_chest;

    const ALICE: address = @0xA;

    #[test]
    fun test_create_fund_spend() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        let cap = war_chest::create<SUI>(100, 500, 10_000, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t = scenario.take_shared<war_chest::Treasury<SUI>>();

        war_chest::fund(&mut t, coin::mint_for_testing<SUI>(1000, scenario.ctx()));
        assert!(war_chest::balance_of(&t) == 1000);

        let mut agent = war_chest::issue_agent(&t, &cap, b"bot-1", 300, scenario.ctx());
        assert!(war_chest::agent_budget(&agent) == 300);

        let c = war_chest::spend(&mut t, &mut agent, 50, &clock, scenario.ctx());
        assert!(coin::value(&c) == 50);
        assert!(war_chest::agent_spent(&agent) == 50);
        assert!(war_chest::balance_of(&t) == 950);
        assert!(war_chest::total_spent(&t) == 50);
        coin::burn_for_testing(c);

        war_chest::destroy_agent_key(agent);
        war_chest::destroy_treasury_cap(cap);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = war_chest::EExceedsPerTxLimit)]
    fun test_per_tx_limit() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());
        let cap = war_chest::create<SUI>(50, 0, 0, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t = scenario.take_shared<war_chest::Treasury<SUI>>();
        war_chest::fund(&mut t, coin::mint_for_testing<SUI>(1000, scenario.ctx()));
        let mut agent = war_chest::issue_agent(&t, &cap, b"bot", 0, scenario.ctx());

        let c = war_chest::spend(&mut t, &mut agent, 51, &clock, scenario.ctx());
        coin::burn_for_testing(c);

        war_chest::destroy_agent_key(agent);
        war_chest::destroy_treasury_cap(cap);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = war_chest::EExceedsBudget)]
    fun test_budget_limit() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());
        let cap = war_chest::create<SUI>(0, 0, 0, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t = scenario.take_shared<war_chest::Treasury<SUI>>();
        war_chest::fund(&mut t, coin::mint_for_testing<SUI>(1000, scenario.ctx()));
        let mut agent = war_chest::issue_agent(&t, &cap, b"bot", 100, scenario.ctx());

        let c = war_chest::spend(&mut t, &mut agent, 101, &clock, scenario.ctx());
        coin::burn_for_testing(c);

        war_chest::destroy_agent_key(agent);
        war_chest::destroy_treasury_cap(cap);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    fun test_epoch_reset() {
        let mut scenario = ts::begin(ALICE);
        let mut clock = clock::create_for_testing(scenario.ctx());
        let cap = war_chest::create<SUI>(0, 100, 10_000, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t = scenario.take_shared<war_chest::Treasury<SUI>>();
        war_chest::fund(&mut t, coin::mint_for_testing<SUI>(5000, scenario.ctx()));
        let mut agent = war_chest::issue_agent(&t, &cap, b"bot", 0, scenario.ctx());

        let c = war_chest::spend(&mut t, &mut agent, 80, &clock, scenario.ctx());
        coin::burn_for_testing(c);

        clock::set_for_testing(&mut clock, 15_000);

        let c = war_chest::spend(&mut t, &mut agent, 100, &clock, scenario.ctx());
        coin::burn_for_testing(c);

        war_chest::destroy_agent_key(agent);
        war_chest::destroy_treasury_cap(cap);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    fun test_freeze_and_revoke() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());
        let cap = war_chest::create<SUI>(0, 0, 0, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t = scenario.take_shared<war_chest::Treasury<SUI>>();
        war_chest::fund(&mut t, coin::mint_for_testing<SUI>(1000, scenario.ctx()));
        let agent = war_chest::issue_agent(&t, &cap, b"bot", 0, scenario.ctx());

        war_chest::set_frozen(&mut t, &cap, true);
        assert!(war_chest::is_frozen(&t));

        war_chest::set_frozen(&mut t, &cap, false);

        war_chest::revoke(&mut t, &cap, object::id(&agent));

        war_chest::destroy_agent_key(agent);
        war_chest::destroy_treasury_cap(cap);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    fun test_withdraw() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());
        let cap = war_chest::create<SUI>(0, 0, 0, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t = scenario.take_shared<war_chest::Treasury<SUI>>();
        war_chest::fund(&mut t, coin::mint_for_testing<SUI>(500, scenario.ctx()));

        let c = war_chest::withdraw(&mut t, &cap, 200, scenario.ctx());
        assert!(coin::value(&c) == 200);
        assert!(war_chest::balance_of(&t) == 300);
        coin::burn_for_testing(c);

        war_chest::destroy_treasury_cap(cap);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    fun test_set_limits() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());
        let cap = war_chest::create<SUI>(0, 0, 0, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t = scenario.take_shared<war_chest::Treasury<SUI>>();

        war_chest::set_limits(&mut t, &cap, 999, 5000, 60_000);

        war_chest::destroy_treasury_cap(cap);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    // === Additional coverage tests ===

    #[test]
    #[expected_failure(abort_code = war_chest::EFrozen)]
    fun test_spend_frozen() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());
        let cap = war_chest::create<SUI>(0, 0, 0, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t = scenario.take_shared<war_chest::Treasury<SUI>>();
        war_chest::fund(&mut t, coin::mint_for_testing<SUI>(1000, scenario.ctx()));
        let mut agent = war_chest::issue_agent(&t, &cap, b"bot", 0, scenario.ctx());

        war_chest::set_frozen(&mut t, &cap, true);

        let c = war_chest::spend(&mut t, &mut agent, 10, &clock, scenario.ctx());
        coin::burn_for_testing(c);

        war_chest::destroy_agent_key(agent);
        war_chest::destroy_treasury_cap(cap);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = war_chest::ERevoked)]
    fun test_spend_revoked_agent() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());
        let cap = war_chest::create<SUI>(0, 0, 0, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t = scenario.take_shared<war_chest::Treasury<SUI>>();
        war_chest::fund(&mut t, coin::mint_for_testing<SUI>(1000, scenario.ctx()));
        let mut agent = war_chest::issue_agent(&t, &cap, b"bot", 0, scenario.ctx());

        war_chest::revoke(&mut t, &cap, object::id(&agent));

        let c = war_chest::spend(&mut t, &mut agent, 10, &clock, scenario.ctx());
        coin::burn_for_testing(c);

        war_chest::destroy_agent_key(agent);
        war_chest::destroy_treasury_cap(cap);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = war_chest::EExceedsEpochLimit)]
    fun test_epoch_limit_exceeded() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());
        let cap = war_chest::create<SUI>(0, 100, 10_000, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t = scenario.take_shared<war_chest::Treasury<SUI>>();
        war_chest::fund(&mut t, coin::mint_for_testing<SUI>(5000, scenario.ctx()));
        let mut agent = war_chest::issue_agent(&t, &cap, b"bot", 0, scenario.ctx());

        // Spend up to epoch limit
        let c = war_chest::spend(&mut t, &mut agent, 100, &clock, scenario.ctx());
        coin::burn_for_testing(c);

        // Try to spend 1 more in same epoch
        let c = war_chest::spend(&mut t, &mut agent, 1, &clock, scenario.ctx());
        coin::burn_for_testing(c);

        war_chest::destroy_agent_key(agent);
        war_chest::destroy_treasury_cap(cap);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = war_chest::EInsufficientBalance)]
    fun test_spend_insufficient_balance() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());
        let cap = war_chest::create<SUI>(0, 0, 0, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t = scenario.take_shared<war_chest::Treasury<SUI>>();
        war_chest::fund(&mut t, coin::mint_for_testing<SUI>(50, scenario.ctx()));
        let mut agent = war_chest::issue_agent(&t, &cap, b"bot", 0, scenario.ctx());

        let c = war_chest::spend(&mut t, &mut agent, 100, &clock, scenario.ctx());
        coin::burn_for_testing(c);

        war_chest::destroy_agent_key(agent);
        war_chest::destroy_treasury_cap(cap);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = war_chest::EZeroAmount)]
    fun test_spend_zero() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());
        let cap = war_chest::create<SUI>(0, 0, 0, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t = scenario.take_shared<war_chest::Treasury<SUI>>();
        war_chest::fund(&mut t, coin::mint_for_testing<SUI>(1000, scenario.ctx()));
        let mut agent = war_chest::issue_agent(&t, &cap, b"bot", 0, scenario.ctx());

        let c = war_chest::spend(&mut t, &mut agent, 0, &clock, scenario.ctx());
        coin::burn_for_testing(c);

        war_chest::destroy_agent_key(agent);
        war_chest::destroy_treasury_cap(cap);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = war_chest::EZeroAmount)]
    fun test_fund_zero() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());
        let cap = war_chest::create<SUI>(0, 0, 0, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t = scenario.take_shared<war_chest::Treasury<SUI>>();
        war_chest::fund(&mut t, coin::mint_for_testing<SUI>(0, scenario.ctx()));

        war_chest::destroy_treasury_cap(cap);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = war_chest::EUnauthorized)]
    fun test_spend_wrong_treasury() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());

        // Create first treasury and issue agent on it
        let cap1 = war_chest::create<SUI>(0, 0, 0, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let t1 = scenario.take_shared<war_chest::Treasury<SUI>>();
        let mut agent = war_chest::issue_agent(&t1, &cap1, b"bot", 0, scenario.ctx());
        ts::return_shared(t1);

        // Create second treasury (agent doesn't belong to it)
        scenario.next_tx(ALICE);
        let cap2 = war_chest::create<SUI>(0, 0, 0, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t2 = scenario.take_shared<war_chest::Treasury<SUI>>();
        war_chest::fund(&mut t2, coin::mint_for_testing<SUI>(1000, scenario.ctx()));

        // Agent's treasury_id points to t1, not t2 → EUnauthorized in spend
        let c = war_chest::spend(&mut t2, &mut agent, 10, &clock, scenario.ctx());
        coin::burn_for_testing(c);

        war_chest::destroy_agent_key(agent);
        war_chest::destroy_treasury_cap(cap1);
        war_chest::destroy_treasury_cap(cap2);
        ts::return_shared(t2);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = war_chest::EInsufficientBalance)]
    fun test_withdraw_insufficient() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());
        let cap = war_chest::create<SUI>(0, 0, 0, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut t = scenario.take_shared<war_chest::Treasury<SUI>>();
        war_chest::fund(&mut t, coin::mint_for_testing<SUI>(50, scenario.ctx()));

        let c = war_chest::withdraw(&mut t, &cap, 100, scenario.ctx());
        coin::burn_for_testing(c);

        war_chest::destroy_treasury_cap(cap);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = war_chest::EUnauthorized)]
    fun test_issue_agent_unauthorized() {
        let mut scenario = ts::begin(ALICE);
        let clock = clock::create_for_testing(scenario.ctx());
        let cap1 = war_chest::create<SUI>(0, 0, 0, &clock, scenario.ctx());

        scenario.next_tx(ALICE);
        let t = scenario.take_shared<war_chest::Treasury<SUI>>();

        // Create a second treasury to get a foreign cap
        let cap2 = war_chest::create<SUI>(0, 0, 0, &clock, scenario.ctx());

        // Use cap2 on treasury1 → EUnauthorized
        let agent = war_chest::issue_agent(&t, &cap2, b"bot", 100, scenario.ctx());

        war_chest::destroy_agent_key(agent);
        war_chest::destroy_treasury_cap(cap1);
        war_chest::destroy_treasury_cap(cap2);
        ts::return_shared(t);
        clock::destroy_for_testing(clock);
        scenario.end();
    }
}
