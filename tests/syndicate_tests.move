#[test_only]
module agent007::syndicate_tests {
    use sui::coin;
    use sui::test_scenario as ts;
    use sui::sui::SUI;
    use agent007::syndicate;

    const ALICE: address = @0xA;
    const BOB: address = @0xB;
    const CAROL: address = @0xC;

    #[test]
    fun test_distribute_two_recipients() {
        let mut scenario = ts::begin(ALICE);

        let cap = syndicate::create(
            vector[BOB, CAROL],
            vector[7000, 3000],
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut s = scenario.take_shared<syndicate::Splitter>();
        assert!(syndicate::num_recipients(&s) == 2);

        syndicate::distribute(&mut s, coin::mint_for_testing<SUI>(1000, scenario.ctx()), scenario.ctx());
        assert!(syndicate::total_distributed(&s) == 1000);
        ts::return_shared(s);

        scenario.next_tx(BOB);
        let c = scenario.take_from_sender<coin::Coin<SUI>>();
        assert!(coin::value(&c) == 700);
        ts::return_to_sender(&scenario, c);

        scenario.next_tx(CAROL);
        let c = scenario.take_from_sender<coin::Coin<SUI>>();
        assert!(coin::value(&c) == 300);
        ts::return_to_sender(&scenario, c);

        syndicate::destroy_cap(cap);
        scenario.end();
    }

    #[test]
    fun test_distribute_three_recipients_with_rounding() {
        let mut scenario = ts::begin(ALICE);

        let cap = syndicate::create(
            vector[ALICE, BOB, CAROL],
            vector[3333, 3333, 3334],
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut s = scenario.take_shared<syndicate::Splitter>();

        syndicate::distribute(&mut s, coin::mint_for_testing<SUI>(100, scenario.ctx()), scenario.ctx());
        ts::return_shared(s);

        scenario.next_tx(ALICE);
        let c = scenario.take_from_sender<coin::Coin<SUI>>();
        assert!(coin::value(&c) == 33);
        ts::return_to_sender(&scenario, c);

        scenario.next_tx(BOB);
        let c = scenario.take_from_sender<coin::Coin<SUI>>();
        assert!(coin::value(&c) == 33);
        ts::return_to_sender(&scenario, c);

        scenario.next_tx(CAROL);
        let c = scenario.take_from_sender<coin::Coin<SUI>>();
        assert!(coin::value(&c) == 34);
        ts::return_to_sender(&scenario, c);

        syndicate::destroy_cap(cap);
        scenario.end();
    }

    #[test]
    fun test_update_shares() {
        let mut scenario = ts::begin(ALICE);

        let cap = syndicate::create(
            vector[BOB, CAROL],
            vector[5000, 5000],
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut s = scenario.take_shared<syndicate::Splitter>();

        syndicate::update_shares(&mut s, &cap, vector[BOB, CAROL], vector[8000, 2000]);
        assert!(syndicate::num_recipients(&s) == 2);
        ts::return_shared(s);

        syndicate::destroy_cap(cap);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = syndicate::EBadShares)]
    fun test_bad_shares_sum() {
        let mut scenario = ts::begin(ALICE);
        let cap = syndicate::create(
            vector[BOB, CAROL],
            vector[5000, 4000],
            scenario.ctx(),
        );
        syndicate::destroy_cap(cap);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = syndicate::EMismatchedLengths)]
    fun test_mismatched_lengths() {
        let mut scenario = ts::begin(ALICE);
        let cap = syndicate::create(
            vector[BOB, CAROL],
            vector[10000],
            scenario.ctx(),
        );
        syndicate::destroy_cap(cap);
        scenario.end();
    }

    // === Additional coverage tests ===

    #[test]
    #[expected_failure(abort_code = syndicate::ENoRecipients)]
    fun test_no_recipients() {
        let mut scenario = ts::begin(ALICE);
        let cap = syndicate::create(
            vector[],
            vector[],
            scenario.ctx(),
        );
        syndicate::destroy_cap(cap);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = syndicate::EUnauthorized)]
    fun test_update_shares_unauthorized() {
        let mut scenario = ts::begin(ALICE);

        let cap1 = syndicate::create(
            vector[BOB, CAROL],
            vector[5000, 5000],
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut s = scenario.take_shared<syndicate::Splitter>();

        // Create second splitter while holding the first to get a foreign cap
        let cap2 = syndicate::create(
            vector[BOB, CAROL],
            vector[5000, 5000],
            scenario.ctx(),
        );

        // Use cap2 (points to splitter2) on splitter1 → EUnauthorized
        syndicate::update_shares(&mut s, &cap2, vector[BOB, CAROL], vector[8000, 2000]);
        ts::return_shared(s);

        syndicate::destroy_cap(cap1);
        syndicate::destroy_cap(cap2);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = syndicate::EZeroAmount)]
    fun test_distribute_zero() {
        let mut scenario = ts::begin(ALICE);

        let cap = syndicate::create(
            vector[BOB, CAROL],
            vector[5000, 5000],
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut s = scenario.take_shared<syndicate::Splitter>();
        syndicate::distribute(&mut s, coin::mint_for_testing<SUI>(0, scenario.ctx()), scenario.ctx());
        ts::return_shared(s);

        syndicate::destroy_cap(cap);
        scenario.end();
    }

    #[test]
    fun test_single_recipient() {
        let mut scenario = ts::begin(ALICE);

        let cap = syndicate::create(
            vector[BOB],
            vector[10000], // 100% to BOB
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut s = scenario.take_shared<syndicate::Splitter>();
        syndicate::distribute(&mut s, coin::mint_for_testing<SUI>(777, scenario.ctx()), scenario.ctx());
        ts::return_shared(s);

        scenario.next_tx(BOB);
        let c = scenario.take_from_sender<coin::Coin<SUI>>();
        assert!(coin::value(&c) == 777);
        ts::return_to_sender(&scenario, c);

        syndicate::destroy_cap(cap);
        scenario.end();
    }
}
