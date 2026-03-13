#[test_only]
module agent007::pipeline_tests {
    use sui::coin;
    use sui::clock;
    use sui::test_scenario as ts;
    use sui::sui::SUI;
    use agent007::pipeline;

    const SENDER: address = @0xA;
    const RECIPIENT: address = @0xB;

    #[test]
    fun test_create_and_claim() {
        let mut scenario = ts::begin(SENDER);
        let mut clock = clock::create_for_testing(scenario.ctx());

        let cap = pipeline::create(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            RECIPIENT,
            10_000,
            &clock,
            scenario.ctx(),
        );

        // At t=0, nothing vested
        scenario.next_tx(RECIPIENT);
        let s = scenario.take_shared<pipeline::Stream<SUI>>();
        assert!(pipeline::vested(&s, &clock) == 0);
        assert!(pipeline::claimable(&s, &clock) == 0);
        assert!(pipeline::total_amount(&s) == 1000);
        assert!(pipeline::recipient(&s) == RECIPIENT);
        assert!(!pipeline::is_cancelled(&s));
        ts::return_shared(s);

        // At t=5000 (50%), 500 vested
        clock::set_for_testing(&mut clock, 5_000);
        scenario.next_tx(RECIPIENT);
        let mut s = scenario.take_shared<pipeline::Stream<SUI>>();
        assert!(pipeline::vested(&s, &clock) == 500);

        let c = pipeline::claim(&mut s, &clock, scenario.ctx());
        assert!(coin::value(&c) == 500);
        assert!(pipeline::claimed_amount(&s) == 500);
        coin::burn_for_testing(c);
        ts::return_shared(s);

        // At t=10000 (100%), remaining 500
        clock::set_for_testing(&mut clock, 10_000);
        scenario.next_tx(RECIPIENT);
        let mut s = scenario.take_shared<pipeline::Stream<SUI>>();
        assert!(pipeline::vested(&s, &clock) == 1000);
        assert!(pipeline::claimable(&s, &clock) == 500);

        let c = pipeline::claim(&mut s, &clock, scenario.ctx());
        assert!(coin::value(&c) == 500);
        coin::burn_for_testing(c);
        ts::return_shared(s);

        pipeline::destroy_cap(cap);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    fun test_cancel_mid_stream() {
        let mut scenario = ts::begin(SENDER);
        let mut clock = clock::create_for_testing(scenario.ctx());

        let cap = pipeline::create(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            RECIPIENT,
            10_000,
            &clock,
            scenario.ctx(),
        );

        clock::set_for_testing(&mut clock, 3_000);
        scenario.next_tx(SENDER);
        let mut s = scenario.take_shared<pipeline::Stream<SUI>>();

        let (to_recipient, to_sender) = pipeline::cancel(&mut s, &cap, &clock, scenario.ctx());
        assert!(coin::value(&to_recipient) == 300);
        assert!(coin::value(&to_sender) == 700);
        assert!(pipeline::is_cancelled(&s));

        coin::burn_for_testing(to_recipient);
        coin::burn_for_testing(to_sender);
        ts::return_shared(s);

        pipeline::destroy_cap(cap);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    fun test_cancel_after_partial_claim() {
        let mut scenario = ts::begin(SENDER);
        let mut clock = clock::create_for_testing(scenario.ctx());

        let cap = pipeline::create(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            RECIPIENT,
            10_000,
            &clock,
            scenario.ctx(),
        );

        clock::set_for_testing(&mut clock, 5_000);
        scenario.next_tx(RECIPIENT);
        let mut s = scenario.take_shared<pipeline::Stream<SUI>>();
        let c = pipeline::claim(&mut s, &clock, scenario.ctx());
        assert!(coin::value(&c) == 500);
        coin::burn_for_testing(c);
        ts::return_shared(s);

        clock::set_for_testing(&mut clock, 7_000);
        scenario.next_tx(SENDER);
        let mut s = scenario.take_shared<pipeline::Stream<SUI>>();
        let (to_recipient, to_sender) = pipeline::cancel(&mut s, &cap, &clock, scenario.ctx());
        assert!(coin::value(&to_recipient) == 200);
        assert!(coin::value(&to_sender) == 300);
        coin::burn_for_testing(to_recipient);
        coin::burn_for_testing(to_sender);
        ts::return_shared(s);

        pipeline::destroy_cap(cap);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = pipeline::ECancelled)]
    fun test_cannot_claim_after_cancel() {
        let mut scenario = ts::begin(SENDER);
        let mut clock = clock::create_for_testing(scenario.ctx());

        let cap = pipeline::create(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            RECIPIENT,
            10_000,
            &clock,
            scenario.ctx(),
        );

        clock::set_for_testing(&mut clock, 5_000);
        scenario.next_tx(SENDER);
        let mut s = scenario.take_shared<pipeline::Stream<SUI>>();
        let (r, sn) = pipeline::cancel(&mut s, &cap, &clock, scenario.ctx());
        coin::burn_for_testing(r);
        coin::burn_for_testing(sn);
        ts::return_shared(s);

        scenario.next_tx(RECIPIENT);
        let mut s = scenario.take_shared<pipeline::Stream<SUI>>();
        let c = pipeline::claim(&mut s, &clock, scenario.ctx());
        coin::burn_for_testing(c);
        ts::return_shared(s);

        pipeline::destroy_cap(cap);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = pipeline::ENotRecipient)]
    fun test_only_recipient_can_claim() {
        let mut scenario = ts::begin(SENDER);
        let mut clock = clock::create_for_testing(scenario.ctx());

        let cap = pipeline::create(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            RECIPIENT,
            10_000,
            &clock,
            scenario.ctx(),
        );

        clock::set_for_testing(&mut clock, 5_000);
        scenario.next_tx(SENDER);
        let mut s = scenario.take_shared<pipeline::Stream<SUI>>();
        let c = pipeline::claim(&mut s, &clock, scenario.ctx());
        coin::burn_for_testing(c);
        ts::return_shared(s);

        pipeline::destroy_cap(cap);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    // === Additional coverage tests ===

    #[test]
    fun test_vested_after_cancelled_returns_claimed() {
        let mut scenario = ts::begin(SENDER);
        let mut clock = clock::create_for_testing(scenario.ctx());

        let cap = pipeline::create(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            RECIPIENT,
            10_000,
            &clock,
            scenario.ctx(),
        );

        clock::set_for_testing(&mut clock, 5_000);
        scenario.next_tx(SENDER);
        let mut s = scenario.take_shared<pipeline::Stream<SUI>>();
        let (r, sn) = pipeline::cancel(&mut s, &cap, &clock, scenario.ctx());
        coin::burn_for_testing(r);
        coin::burn_for_testing(sn);

        // After cancel, vested() returns s.claimed
        assert!(pipeline::vested(&s, &clock) == 500);

        // Advance time — vested still returns claimed (frozen at cancel point)
        clock::set_for_testing(&mut clock, 20_000);
        assert!(pipeline::vested(&s, &clock) == 500);

        ts::return_shared(s);
        pipeline::destroy_cap(cap);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    fun test_claim_at_full_vesting() {
        let mut scenario = ts::begin(SENDER);
        let mut clock = clock::create_for_testing(scenario.ctx());

        let cap = pipeline::create(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            RECIPIENT,
            10_000,
            &clock,
            scenario.ctx(),
        );

        // Jump past end
        clock::set_for_testing(&mut clock, 20_000);
        scenario.next_tx(RECIPIENT);
        let mut s = scenario.take_shared<pipeline::Stream<SUI>>();
        assert!(pipeline::vested(&s, &clock) == 1000);
        let c = pipeline::claim(&mut s, &clock, scenario.ctx());
        assert!(coin::value(&c) == 1000);
        coin::burn_for_testing(c);
        ts::return_shared(s);

        pipeline::destroy_cap(cap);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = pipeline::ENothingToClaim)]
    fun test_claim_nothing() {
        let mut scenario = ts::begin(SENDER);
        let clock = clock::create_for_testing(scenario.ctx());

        let cap = pipeline::create(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            RECIPIENT,
            10_000,
            &clock,
            scenario.ctx(),
        );

        // At t=0, nothing to claim
        scenario.next_tx(RECIPIENT);
        let mut s = scenario.take_shared<pipeline::Stream<SUI>>();
        let c = pipeline::claim(&mut s, &clock, scenario.ctx());
        coin::burn_for_testing(c);
        ts::return_shared(s);

        pipeline::destroy_cap(cap);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = pipeline::EZeroAmount)]
    fun test_create_zero_amount() {
        let mut scenario = ts::begin(SENDER);
        let clock = clock::create_for_testing(scenario.ctx());

        let cap = pipeline::create(
            coin::mint_for_testing<SUI>(0, scenario.ctx()),
            RECIPIENT,
            10_000,
            &clock,
            scenario.ctx(),
        );

        pipeline::destroy_cap(cap);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = pipeline::EZeroDuration)]
    fun test_create_zero_duration() {
        let mut scenario = ts::begin(SENDER);
        let clock = clock::create_for_testing(scenario.ctx());

        let cap = pipeline::create(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            RECIPIENT,
            0, // zero duration
            &clock,
            scenario.ctx(),
        );

        pipeline::destroy_cap(cap);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = pipeline::EUnauthorized)]
    fun test_cancel_unauthorized() {
        let mut scenario = ts::begin(SENDER);
        let mut clock = clock::create_for_testing(scenario.ctx());

        let cap1 = pipeline::create(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            RECIPIENT,
            10_000,
            &clock,
            scenario.ctx(),
        );

        scenario.next_tx(SENDER);
        let mut s = scenario.take_shared<pipeline::Stream<SUI>>();

        // Create second stream to get a foreign cap
        let cap2 = pipeline::create(
            coin::mint_for_testing<SUI>(500, scenario.ctx()),
            RECIPIENT,
            10_000,
            &clock,
            scenario.ctx(),
        );

        clock::set_for_testing(&mut clock, 5_000);

        // Use cap2 (points to stream2) on stream1 → EUnauthorized
        let (r, sn) = pipeline::cancel(&mut s, &cap2, &clock, scenario.ctx());
        coin::burn_for_testing(r);
        coin::burn_for_testing(sn);
        ts::return_shared(s);

        pipeline::destroy_cap(cap1);
        pipeline::destroy_cap(cap2);
        clock::destroy_for_testing(clock);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = pipeline::ECancelled)]
    fun test_cannot_cancel_twice() {
        let mut scenario = ts::begin(SENDER);
        let mut clock = clock::create_for_testing(scenario.ctx());

        let cap = pipeline::create(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            RECIPIENT,
            10_000,
            &clock,
            scenario.ctx(),
        );

        clock::set_for_testing(&mut clock, 3_000);
        scenario.next_tx(SENDER);
        let mut s = scenario.take_shared<pipeline::Stream<SUI>>();
        let (r, sn) = pipeline::cancel(&mut s, &cap, &clock, scenario.ctx());
        coin::burn_for_testing(r);
        coin::burn_for_testing(sn);

        // Try to cancel again
        let (r2, sn2) = pipeline::cancel(&mut s, &cap, &clock, scenario.ctx());
        coin::burn_for_testing(r2);
        coin::burn_for_testing(sn2);
        ts::return_shared(s);

        pipeline::destroy_cap(cap);
        clock::destroy_for_testing(clock);
        scenario.end();
    }
}
