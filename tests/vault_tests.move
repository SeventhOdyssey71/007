#[test_only]
module agent007::vault_tests {
    use sui::coin;
    use sui::test_scenario as ts;
    use sui::sui::SUI;
    use agent007::vault;

    const ALICE: address = @0xA;

    #[test]
    fun test_deposit_withdraw() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(500, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        let receipt = vault::deposit(&mut v, coin::mint_for_testing<SUI>(10000, scenario.ctx()), 0, scenario.ctx());
        let shares = vault::shares_of(&receipt);
        assert!(shares > 0);
        assert!(vault::total_assets(&v) == 10000);
        assert!(vault::total_shares(&v) == shares);

        let c = vault::withdraw(&mut v, receipt, 0, scenario.ctx());
        assert!(coin::value(&c) >= 9990);
        coin::burn_for_testing(c);

        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    fun test_yield_injection_and_fees() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(1000, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        let receipt = vault::deposit(&mut v, coin::mint_for_testing<SUI>(10000, scenario.ctx()), 0, scenario.ctx());

        vault::inject_yield(&mut v, &admin, coin::mint_for_testing<SUI>(1000, scenario.ctx()));
        assert!(vault::accrued_fees(&v) == 100);
        assert!(vault::total_assets(&v) == 10900);

        let fee_coin = vault::collect_fees(&mut v, &admin, scenario.ctx());
        assert!(coin::value(&fee_coin) == 100);
        coin::burn_for_testing(fee_coin);

        let c = vault::withdraw(&mut v, receipt, 0, scenario.ctx());
        assert!(coin::value(&c) > 10000);
        coin::burn_for_testing(c);

        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    fun test_share_split_merge() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        let mut receipt = vault::deposit(&mut v, coin::mint_for_testing<SUI>(10000, scenario.ctx()), 0, scenario.ctx());
        let original_shares = vault::shares_of(&receipt);

        let half = original_shares / 2;
        let split_receipt = vault::split(&mut receipt, half, scenario.ctx());
        assert!(vault::shares_of(&receipt) == original_shares - half);
        assert!(vault::shares_of(&split_receipt) == half);

        let merged = vault::merge(receipt, split_receipt, scenario.ctx());
        assert!(vault::shares_of(&merged) == original_shares);

        vault::destroy_receipt(merged);
        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = vault::EPaused)]
    fun test_paused_blocks_deposit() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();
        vault::set_paused(&mut v, &admin, true);

        let r = vault::deposit(&mut v, coin::mint_for_testing<SUI>(1000, scenario.ctx()), 0, scenario.ctx());
        vault::destroy_receipt(r);

        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = vault::EDepositCapExceeded)]
    fun test_deposit_cap() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 5000, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        let r = vault::deposit(&mut v, coin::mint_for_testing<SUI>(6000, scenario.ctx()), 0, scenario.ctx());
        vault::destroy_receipt(r);

        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    fun test_exchange_rate() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let v = scenario.take_shared<vault::Vault<SUI>>();

        let (num, den) = vault::exchange_rate(&v);
        assert!(num == 1 && den == 1000);

        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    // === Additional coverage tests ===

    #[test]
    fun test_zero_fee_yield_injection() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 0, scenario.ctx()); // 0% fee

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        let _r = vault::deposit(&mut v, coin::mint_for_testing<SUI>(10000, scenario.ctx()), 0, scenario.ctx());

        // Inject yield with 0% fee — no fee deducted
        vault::inject_yield(&mut v, &admin, coin::mint_for_testing<SUI>(1000, scenario.ctx()));
        assert!(vault::accrued_fees(&v) == 0);
        assert!(vault::total_assets(&v) == 11000);

        vault::destroy_receipt(_r);
        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    fun test_convert_to_shares_and_assets() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        let r = vault::deposit(&mut v, coin::mint_for_testing<SUI>(10000, scenario.ctx()), 0, scenario.ctx());

        let shares = vault::convert_to_shares(&v, 5000);
        assert!(shares > 0);

        let assets = vault::convert_to_assets(&v, shares);
        assert!(assets > 0);

        vault::destroy_receipt(r);
        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    fun test_set_deposit_cap() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        vault::set_deposit_cap(&mut v, &admin, 50000);
        assert!(vault::deposit_cap(&v) == 50000);

        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    fun test_update_fee() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(500, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        vault::update_fee(&mut v, &admin, 1000);
        // Verify by injecting yield and checking fee
        let r = vault::deposit(&mut v, coin::mint_for_testing<SUI>(10000, scenario.ctx()), 0, scenario.ctx());
        vault::inject_yield(&mut v, &admin, coin::mint_for_testing<SUI>(1000, scenario.ctx()));
        // 10% of 1000 = 100
        assert!(vault::accrued_fees(&v) == 100);

        vault::destroy_receipt(r);
        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = vault::EFeeTooHigh)]
    fun test_create_fee_too_high() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(2001, 0, scenario.ctx()); // > MAX_FEE_BPS
        vault::destroy_admin(admin);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = vault::EFeeTooHigh)]
    fun test_update_fee_too_high() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        vault::update_fee(&mut v, &admin, 2001);

        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = vault::EPaused)]
    fun test_paused_blocks_withdraw() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        let r = vault::deposit(&mut v, coin::mint_for_testing<SUI>(1000, scenario.ctx()), 0, scenario.ctx());
        vault::set_paused(&mut v, &admin, true);

        let c = vault::withdraw(&mut v, r, 0, scenario.ctx());
        coin::burn_for_testing(c);

        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = vault::ESlippage)]
    fun test_deposit_slippage() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        // Deposit with impossibly high min_shares
        let r = vault::deposit(&mut v, coin::mint_for_testing<SUI>(1000, scenario.ctx()), 999999999, scenario.ctx());
        vault::destroy_receipt(r);

        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = vault::ESlippage)]
    fun test_withdraw_slippage() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        let r = vault::deposit(&mut v, coin::mint_for_testing<SUI>(1000, scenario.ctx()), 0, scenario.ctx());
        let c = vault::withdraw(&mut v, r, 999999, scenario.ctx()); // impossibly high min_assets
        coin::burn_for_testing(c);

        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = vault::EZeroAmount)]
    fun test_inject_yield_zero() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(500, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        vault::inject_yield(&mut v, &admin, coin::mint_for_testing<SUI>(0, scenario.ctx()));

        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = vault::EUnauthorized)]
    fun test_vault_admin_unauthorized() {
        let mut scenario = ts::begin(ALICE);
        let admin1 = vault::create<SUI>(0, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        // Create second vault to get foreign admin
        let admin2 = vault::create<SUI>(0, 0, scenario.ctx());

        // Use admin2 on vault1 → EUnauthorized
        vault::set_paused(&mut v, &admin2, true);

        vault::destroy_admin(admin1);
        vault::destroy_admin(admin2);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    fun test_deposit_within_cap() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 10000, scenario.ctx()); // cap = 10000

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        // Deposit within cap → should succeed
        let r = vault::deposit(&mut v, coin::mint_for_testing<SUI>(5000, scenario.ctx()), 0, scenario.ctx());
        assert!(vault::total_assets(&v) == 5000);

        vault::destroy_receipt(r);
        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = vault::EInsufficientShares)]
    fun test_split_zero_shares() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        let mut r = vault::deposit(&mut v, coin::mint_for_testing<SUI>(1000, scenario.ctx()), 0, scenario.ctx());
        // Try to split 0 shares → EInsufficientShares
        let s = vault::split(&mut r, 0, scenario.ctx());
        vault::destroy_receipt(s);

        vault::destroy_receipt(r);
        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = vault::EInsufficientShares)]
    fun test_split_all_shares() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        let mut r = vault::deposit(&mut v, coin::mint_for_testing<SUI>(1000, scenario.ctx()), 0, scenario.ctx());
        let all = vault::shares_of(&r);
        // Try to split ALL shares (not less than) → EInsufficientShares
        let s = vault::split(&mut r, all, scenario.ctx());
        vault::destroy_receipt(s);

        vault::destroy_receipt(r);
        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = vault::EVaultMismatch)]
    fun test_merge_vault_mismatch() {
        let mut scenario = ts::begin(ALICE);
        let admin1 = vault::create<SUI>(0, 0, scenario.ctx());
        let admin2 = vault::create<SUI>(0, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        // Take both vaults simultaneously to guarantee different IDs
        let mut v1 = scenario.take_shared<vault::Vault<SUI>>();
        let mut v2 = scenario.take_shared<vault::Vault<SUI>>();

        let r1 = vault::deposit(&mut v1, coin::mint_for_testing<SUI>(1000, scenario.ctx()), 0, scenario.ctx());
        let r2 = vault::deposit(&mut v2, coin::mint_for_testing<SUI>(1000, scenario.ctx()), 0, scenario.ctx());

        // r1.vault_id = v1.id, r2.vault_id = v2.id, v1.id ≠ v2.id
        let merged = vault::merge(r1, r2, scenario.ctx());
        vault::destroy_receipt(merged);

        ts::return_shared(v1);
        ts::return_shared(v2);
        vault::destroy_admin(admin1);
        vault::destroy_admin(admin2);
        scenario.end();
    }

    #[test]
    #[expected_failure(abort_code = vault::EZeroAmount)]
    fun test_deposit_shares_round_to_zero() {
        let mut scenario = ts::begin(ALICE);
        let admin = vault::create<SUI>(0, 0, scenario.ctx());

        scenario.next_tx(ALICE);
        let mut v = scenario.take_shared<vault::Vault<SUI>>();

        // Inflate vault assets without shares via yield injection
        vault::inject_yield(&mut v, &admin, coin::mint_for_testing<SUI>(10_000_000, scenario.ctx()));

        // Tiny deposit rounds to 0 shares → EZeroAmount
        let r = vault::deposit(&mut v, coin::mint_for_testing<SUI>(1, scenario.ctx()), 0, scenario.ctx());
        vault::destroy_receipt(r);

        vault::destroy_admin(admin);
        ts::return_shared(v);
        scenario.end();
    }
}
