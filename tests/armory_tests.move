#[test_only]
module agent007::armory_tests {
    use sui::coin;
    use sui::test_scenario as ts;
    use sui::sui::SUI;
    use agent007::armory;

    const ALICE: address = @0xA;

    #[test]
    fun test_borrow_and_repay() {
        let mut scenario = ts::begin(ALICE);

        let admin = armory::create<SUI>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut lender = scenario.take_shared<armory::FlashLender<SUI>>();
        assert!(armory::available(&lender) == 10000);
        assert!(armory::fee_bps(&lender) == 50);

        let (borrowed, receipt) = armory::borrow(&mut lender, 5000, scenario.ctx());
        assert!(coin::value(&borrowed) == 5000);
        assert!(armory::repay_amount(&receipt) == 5025);

        coin::burn_for_testing(borrowed);
        armory::repay(
            &mut lender,
            receipt,
            coin::mint_for_testing<SUI>(5025, scenario.ctx()),
        );

        assert!(armory::available(&lender) == 10025);
        assert!(armory::total_fees_earned(&lender) == 25);
        assert!(armory::total_volume(&lender) == 5000);

        armory::destroy_admin(admin);
        ts::return_shared(lender);
        scenario.end();
    }

    #[test]
    fun test_overpayment() {
        let mut scenario = ts::begin(ALICE);

        let admin = armory::create<SUI>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut lender = scenario.take_shared<armory::FlashLender<SUI>>();

        let (borrowed, receipt) = armory::borrow(&mut lender, 1000, scenario.ctx());
        coin::burn_for_testing(borrowed);

        let repay_needed = armory::repay_amount(&receipt);
        armory::repay(
            &mut lender,
            receipt,
            coin::mint_for_testing<SUI>(repay_needed + 100, scenario.ctx()),
        );

        assert!(armory::available(&lender) == 10000 + repay_needed - 1000 + 100);

        armory::destroy_admin(admin);
        ts::return_shared(lender);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = armory::ERepaymentInsufficient)]
    fun test_underpayment_fails() {
        let mut scenario = ts::begin(ALICE);

        let admin = armory::create<SUI>(
            coin::mint_for_testing<SUI>(10000, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut lender = scenario.take_shared<armory::FlashLender<SUI>>();

        let (borrowed, receipt) = armory::borrow(&mut lender, 1000, scenario.ctx());
        coin::burn_for_testing(borrowed);

        armory::repay(
            &mut lender,
            receipt,
            coin::mint_for_testing<SUI>(999, scenario.ctx()),
        );

        armory::destroy_admin(admin);
        ts::return_shared(lender);
        scenario.end();
    }

    #[test]
    fun test_admin_deposit_withdraw() {
        let mut scenario = ts::begin(ALICE);

        let admin = armory::create<SUI>(
            coin::mint_for_testing<SUI>(5000, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut lender = scenario.take_shared<armory::FlashLender<SUI>>();

        armory::deposit_reserve(&mut lender, &admin, coin::mint_for_testing<SUI>(3000, scenario.ctx()));
        assert!(armory::available(&lender) == 8000);

        let c = armory::withdraw_reserve(&mut lender, &admin, 2000, scenario.ctx());
        assert!(coin::value(&c) == 2000);
        assert!(armory::available(&lender) == 6000);
        coin::burn_for_testing(c);

        armory::destroy_admin(admin);
        ts::return_shared(lender);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = armory::EInsufficientReserve)]
    fun test_borrow_exceeds_reserve() {
        let mut scenario = ts::begin(ALICE);

        let admin = armory::create<SUI>(
            coin::mint_for_testing<SUI>(100, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut lender = scenario.take_shared<armory::FlashLender<SUI>>();

        let (c, r) = armory::borrow(&mut lender, 200, scenario.ctx());
        coin::burn_for_testing(c);
        armory::repay(&mut lender, r, coin::mint_for_testing<SUI>(201, scenario.ctx()));

        armory::destroy_admin(admin);
        ts::return_shared(lender);
        scenario.end();
    }

    // === Additional coverage tests ===

    #[test]
    fun test_update_fee() {
        let mut scenario = ts::begin(ALICE);

        let admin = armory::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut lender = scenario.take_shared<armory::FlashLender<SUI>>();

        armory::update_fee(&mut lender, &admin, 75);
        assert!(armory::fee_bps(&lender) == 75);

        armory::destroy_admin(admin);
        ts::return_shared(lender);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = armory::EFeeTooHigh)]
    fun test_create_fee_too_high() {
        let mut scenario = ts::begin(ALICE);

        let admin = armory::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            101, // > MAX_FEE_BPS (100)
            scenario.ctx(),
        );

        armory::destroy_admin(admin);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = armory::EFeeTooHigh)]
    fun test_update_fee_too_high() {
        let mut scenario = ts::begin(ALICE);

        let admin = armory::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut lender = scenario.take_shared<armory::FlashLender<SUI>>();

        armory::update_fee(&mut lender, &admin, 101);

        armory::destroy_admin(admin);
        ts::return_shared(lender);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = armory::EZeroAmount)]
    fun test_borrow_zero() {
        let mut scenario = ts::begin(ALICE);

        let admin = armory::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut lender = scenario.take_shared<armory::FlashLender<SUI>>();

        let (c, r) = armory::borrow(&mut lender, 0, scenario.ctx());
        coin::burn_for_testing(c);
        armory::repay(&mut lender, r, coin::mint_for_testing<SUI>(1, scenario.ctx()));

        armory::destroy_admin(admin);
        ts::return_shared(lender);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = armory::EWrongLender)]
    fun test_repay_wrong_lender() {
        let mut scenario = ts::begin(ALICE);

        let admin1 = armory::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            50,
            scenario.ctx(),
        );
        let admin2 = armory::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        // Take both lenders simultaneously
        let mut la = scenario.take_shared<armory::FlashLender<SUI>>();
        let mut lb = scenario.take_shared<armory::FlashLender<SUI>>();

        // Borrow from la, try to repay to lb (different ID)
        let (borrowed, receipt) = armory::borrow(&mut la, 100, scenario.ctx());
        coin::burn_for_testing(borrowed);

        armory::repay(&mut lb, receipt, coin::mint_for_testing<SUI>(200, scenario.ctx()));

        ts::return_shared(la);
        ts::return_shared(lb);
        armory::destroy_admin(admin1);
        armory::destroy_admin(admin2);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = armory::EUnauthorized)]
    fun test_deposit_unauthorized() {
        let mut scenario = ts::begin(ALICE);

        // Create first lender only
        let admin1 = armory::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut lender1 = scenario.take_shared<armory::FlashLender<SUI>>();

        // Create second lender while holding lender1 to get a foreign admin
        let admin2 = armory::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        // Use admin2 (points to lender2) on lender1 → EUnauthorized
        armory::deposit_reserve(&mut lender1, &admin2, coin::mint_for_testing<SUI>(100, scenario.ctx()));

        armory::destroy_admin(admin1);
        armory::destroy_admin(admin2);
        ts::return_shared(lender1);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = armory::EInsufficientReserve)]
    fun test_withdraw_exceeds_reserve() {
        let mut scenario = ts::begin(ALICE);

        let admin = armory::create<SUI>(
            coin::mint_for_testing<SUI>(100, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut lender = scenario.take_shared<armory::FlashLender<SUI>>();

        let c = armory::withdraw_reserve(&mut lender, &admin, 200, scenario.ctx());
        coin::burn_for_testing(c);

        armory::destroy_admin(admin);
        ts::return_shared(lender);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = armory::EUnauthorized)]
    fun test_withdraw_unauthorized() {
        let mut scenario = ts::begin(ALICE);

        let admin1 = armory::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut lender1 = scenario.take_shared<armory::FlashLender<SUI>>();

        // Create second lender to get foreign admin
        let admin2 = armory::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        // Use admin2 on lender1 → EUnauthorized
        let c = armory::withdraw_reserve(&mut lender1, &admin2, 100, scenario.ctx());
        coin::burn_for_testing(c);

        armory::destroy_admin(admin1);
        armory::destroy_admin(admin2);
        ts::return_shared(lender1);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = armory::EUnauthorized)]
    fun test_update_fee_unauthorized() {
        let mut scenario = ts::begin(ALICE);

        let admin1 = armory::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        scenario.next_tx(ALICE);
        let mut lender1 = scenario.take_shared<armory::FlashLender<SUI>>();

        // Create second lender to get foreign admin
        let admin2 = armory::create<SUI>(
            coin::mint_for_testing<SUI>(1000, scenario.ctx()),
            50,
            scenario.ctx(),
        );

        // Use admin2 on lender1 → EUnauthorized
        armory::update_fee(&mut lender1, &admin2, 75);

        armory::destroy_admin(admin1);
        armory::destroy_admin(admin2);
        ts::return_shared(lender1);
        scenario.end();
    }
}
