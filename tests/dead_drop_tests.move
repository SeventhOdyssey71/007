#[test_only]
module agent007::dead_drop_tests {
    use sui::coin;
    use sui::clock;
    use sui::test_scenario as ts;
    use sui::sui::SUI;
    use agent007::dead_drop;

    const PRINCIPAL: address = @0xA;
    const AGENT: address = @0xB;

    #[test]
    fun test_full_lifecycle() {
        let mut scenario = ts::begin(PRINCIPAL);
        let clock = clock::create_for_testing(scenario.ctx());

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            AGENT,
            100_000,
            vector[3000, 3000, 4000],
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(PRINCIPAL);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        assert!(dead_drop::total_amount(&e) == 1000);
        assert!(dead_drop::milestones_approved(&e) == 0);
        assert!(dead_drop::total_milestones(&e) == 3);
        assert!(!dead_drop::is_finalized(&e));

        dead_drop::approve_milestone(&mut e, &clock, scenario.ctx());
        assert!(dead_drop::milestones_approved(&e) == 1);
        assert!(dead_drop::released(&e) == 300);
        assert!(dead_drop::claimable(&e) == 300);
        ts::return_shared(e);

        scenario.next_tx(AGENT);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        let c = dead_drop::claim(&mut e, scenario.ctx());
        assert!(coin::value(&c) == 300);
        assert!(dead_drop::claimed(&e) == 300);
        assert!(dead_drop::claimable(&e) == 0);
        coin::burn_for_testing(c);
        ts::return_shared(e);

        scenario.next_tx(PRINCIPAL);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        dead_drop::approve_milestone(&mut e, &clock, scenario.ctx());
        assert!(dead_drop::released(&e) == 600);
        ts::return_shared(e);

        scenario.next_tx(PRINCIPAL);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        dead_drop::approve_milestone(&mut e, &clock, scenario.ctx());
        assert!(dead_drop::released(&e) == 1000);
        ts::return_shared(e);

        scenario.next_tx(AGENT);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        let c = dead_drop::claim(&mut e, scenario.ctx());
        assert!(coin::value(&c) == 700);
        coin::burn_for_testing(c);
        ts::return_shared(e);

        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    fun test_reclaim_after_deadline() {
        let mut scenario = ts::begin(PRINCIPAL);
        let mut clock = clock::create_for_testing(scenario.ctx());

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            AGENT,
            50_000,
            vector[5000, 5000],
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(PRINCIPAL);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        dead_drop::approve_milestone(&mut e, &clock, scenario.ctx());
        assert!(dead_drop::released(&e) == 500);
        ts::return_shared(e);

        scenario.next_tx(AGENT);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        let c = dead_drop::claim(&mut e, scenario.ctx());
        assert!(coin::value(&c) == 500);
        coin::burn_for_testing(c);
        ts::return_shared(e);

        clock::set_for_testing(&mut clock, 60_000);

        scenario.next_tx(PRINCIPAL);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        let c = dead_drop::reclaim(&mut e, &clock, scenario.ctx());
        assert!(coin::value(&c) == 500);
        assert!(dead_drop::is_finalized(&e));
        coin::burn_for_testing(c);
        ts::return_shared(e);

        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = dead_drop::EDeadlineNotPassed)]
    fun test_cannot_reclaim_before_deadline() {
        let mut scenario = ts::begin(PRINCIPAL);
        let clock = clock::create_for_testing(scenario.ctx());

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            AGENT,
            100_000,
            vector[10000],
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(PRINCIPAL);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        let c = dead_drop::reclaim(&mut e, &clock, scenario.ctx());
        coin::burn_for_testing(c);
        ts::return_shared(e);

        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = dead_drop::ENotAgent)]
    fun test_only_agent_can_claim() {
        let mut scenario = ts::begin(PRINCIPAL);
        let clock = clock::create_for_testing(scenario.ctx());

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            AGENT,
            100_000,
            vector[10000],
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(PRINCIPAL);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        dead_drop::approve_milestone(&mut e, &clock, scenario.ctx());
        ts::return_shared(e);

        scenario.next_tx(PRINCIPAL);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        let c = dead_drop::claim(&mut e, scenario.ctx());
        coin::burn_for_testing(c);
        ts::return_shared(e);

        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = dead_drop::EAllMilestonesComplete)]
    fun test_cannot_over_approve() {
        let mut scenario = ts::begin(PRINCIPAL);
        let clock = clock::create_for_testing(scenario.ctx());

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            AGENT,
            100_000,
            vector[10000],
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(PRINCIPAL);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        dead_drop::approve_milestone(&mut e, &clock, scenario.ctx());
        dead_drop::approve_milestone(&mut e, &clock, scenario.ctx());
        ts::return_shared(e);

        clock::destroy_for_testing(clock);
        scenario.end();
    }

    // === Additional coverage tests ===

    #[test]
    #[expected_failure(abort_code = dead_drop::EDeadlinePassed)]
    fun test_approve_after_deadline() {
        let mut scenario = ts::begin(PRINCIPAL);
        let mut clock = clock::create_for_testing(scenario.ctx());

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            AGENT,
            50_000,
            vector[5000, 5000],
            &clock,
            scenario.ctx(),
        );

        clock::set_for_testing(&mut clock, 60_000);

        scenario.next_tx(PRINCIPAL);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        dead_drop::approve_milestone(&mut e, &clock, scenario.ctx());
        ts::return_shared(e);

        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = dead_drop::EFinalized)]
    fun test_reclaim_twice() {
        let mut scenario = ts::begin(PRINCIPAL);
        let mut clock = clock::create_for_testing(scenario.ctx());

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            AGENT,
            50_000,
            vector[5000, 5000],
            &clock,
            scenario.ctx(),
        );

        clock::set_for_testing(&mut clock, 60_000);

        scenario.next_tx(PRINCIPAL);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        let c = dead_drop::reclaim(&mut e, &clock, scenario.ctx());
        coin::burn_for_testing(c);

        // Try reclaim again
        let c = dead_drop::reclaim(&mut e, &clock, scenario.ctx());
        coin::burn_for_testing(c);
        ts::return_shared(e);

        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = dead_drop::ENothingToClaim)]
    fun test_claim_nothing() {
        let mut scenario = ts::begin(PRINCIPAL);
        let clock = clock::create_for_testing(scenario.ctx());

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            AGENT,
            100_000,
            vector[10000],
            &clock,
            scenario.ctx(),
        );

        // Agent tries to claim before any milestone approved
        scenario.next_tx(AGENT);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        let c = dead_drop::claim(&mut e, scenario.ctx());
        coin::burn_for_testing(c);
        ts::return_shared(e);

        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = dead_drop::EUnauthorized)]
    fun test_approve_not_principal() {
        let mut scenario = ts::begin(PRINCIPAL);
        let clock = clock::create_for_testing(scenario.ctx());

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            AGENT,
            100_000,
            vector[10000],
            &clock,
            scenario.ctx(),
        );

        // Agent tries to approve (only principal can)
        scenario.next_tx(AGENT);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        dead_drop::approve_milestone(&mut e, &clock, scenario.ctx());
        ts::return_shared(e);

        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = dead_drop::EBadMilestones)]
    fun test_bad_milestones() {
        let mut scenario = ts::begin(PRINCIPAL);
        let clock = clock::create_for_testing(scenario.ctx());

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            AGENT,
            100_000,
            vector[5000, 3000], // sum = 8000, not 10000
            &clock,
            scenario.ctx(),
        );

        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = dead_drop::EZeroAmount)]
    fun test_create_zero_amount() {
        let mut scenario = ts::begin(PRINCIPAL);
        let clock = clock::create_for_testing(scenario.ctx());

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(0, scenario.ctx()),
            AGENT,
            100_000,
            vector[10000],
            &clock,
            scenario.ctx(),
        );

        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = dead_drop::EDeadlinePassed)]
    fun test_create_past_deadline() {
        let mut scenario = ts::begin(PRINCIPAL);
        let mut clock = clock::create_for_testing(scenario.ctx());
        clock::set_for_testing(&mut clock, 100_000);

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            AGENT,
            50_000, // deadline in the past
            vector[10000],
            &clock,
            scenario.ctx(),
        );

        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = dead_drop::EFinalized)]
    fun test_approve_after_finalized() {
        let mut scenario = ts::begin(PRINCIPAL);
        let mut clock = clock::create_for_testing(scenario.ctx());

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            AGENT,
            50_000,
            vector[5000, 5000],
            &clock,
            scenario.ctx(),
        );

        clock::set_for_testing(&mut clock, 60_000);

        scenario.next_tx(PRINCIPAL);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        let c = dead_drop::reclaim(&mut e, &clock, scenario.ctx());
        coin::burn_for_testing(c);

        // finalized check (line 91) runs before deadline check (line 92)
        dead_drop::approve_milestone(&mut e, &clock, scenario.ctx());
        ts::return_shared(e);

        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = dead_drop::ENothingToClaim)]
    fun test_reclaim_nothing_unreleased() {
        let mut scenario = ts::begin(PRINCIPAL);
        let mut clock = clock::create_for_testing(scenario.ctx());

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            AGENT,
            50_000,
            vector[10000], // single milestone = 100%
            &clock,
            scenario.ctx(),
        );

        // Approve the only milestone (releases everything)
        scenario.next_tx(PRINCIPAL);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        dead_drop::approve_milestone(&mut e, &clock, scenario.ctx());
        assert!(dead_drop::released(&e) == 1000);
        ts::return_shared(e);

        // Advance past deadline
        clock::set_for_testing(&mut clock, 60_000);

        // Try to reclaim — unreleased = 0 → ENothingToClaim
        scenario.next_tx(PRINCIPAL);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        let c = dead_drop::reclaim(&mut e, &clock, scenario.ctx());
        coin::burn_for_testing(c);
        ts::return_shared(e);

        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = dead_drop::EUnauthorized)]
    fun test_reclaim_not_principal() {
        let mut scenario = ts::begin(PRINCIPAL);
        let mut clock = clock::create_for_testing(scenario.ctx());

        dead_drop::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            AGENT,
            50_000,
            vector[10000],
            &clock,
            scenario.ctx(),
        );

        clock::set_for_testing(&mut clock, 60_000);

        // Agent tries to reclaim (only principal can)
        scenario.next_tx(AGENT);
        let mut e = scenario.take_shared<dead_drop::Escrow<SUI>>();
        let c = dead_drop::reclaim(&mut e, &clock, scenario.ctx());
        coin::burn_for_testing(c);
        ts::return_shared(e);

        clock::destroy_for_testing(clock);
        scenario.end();
    }
}
