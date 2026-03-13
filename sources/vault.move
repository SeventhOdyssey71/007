/// Vault — share-based DeFi vault (ERC-4626 style) with virtual offset defense,
/// performance fees on yield, deposit caps, and pausability.
module agent007::vault {
    use sui::coin::{Self, Coin};
    use sui::balance::{Self, Balance};
    use sui::event;

    use openzeppelin_math::u64 as math;
    use openzeppelin_math::rounding;

    const EZeroAmount: u64 = 0;
    const EInsufficientShares: u64 = 1;
    const EUnauthorized: u64 = 2;
    const EFeeTooHigh: u64 = 3;
    const EPaused: u64 = 4;
    const EDepositCapExceeded: u64 = 5;
    const ESlippage: u64 = 6;
    const EVaultMismatch: u64 = 7;

    const MAX_FEE_BPS: u64 = 2000;
    const BPS: u64 = 10000;
    const VIRTUAL_SHARES: u64 = 1000;
    const VIRTUAL_ASSETS: u64 = 1;

    public struct AdminCap has key, store {
        id: UID,
        vault_id: ID,
    }

    public struct Vault<phantom T> has key {
        id: UID,
        assets: Balance<T>,
        total_shares: u64,
        performance_fee_bps: u64,
        accrued_fees: Balance<T>,
        deposit_cap: u64,
        paused: bool,
        cumulative_deposited: u128,
        cumulative_withdrawn: u128,
    }

    public struct ShareReceipt<phantom T> has key, store {
        id: UID,
        vault_id: ID,
        shares: u64,
    }

    public struct Deposited has copy, drop { vault_id: ID, user: address, assets: u64, shares: u64 }
    public struct Withdrawn has copy, drop { vault_id: ID, user: address, shares: u64, assets: u64 }
    public struct YieldInjected has copy, drop { vault_id: ID, gross: u64, fee: u64, net: u64 }
    public struct FeeCollected has copy, drop { vault_id: ID, amount: u64 }

    fun effective_assets<T>(v: &Vault<T>): u64 {
        balance::value(&v.assets) + VIRTUAL_ASSETS
    }

    fun effective_shares<T>(v: &Vault<T>): u64 {
        v.total_shares + VIRTUAL_SHARES
    }

    fun assert_admin<T>(v: &Vault<T>, admin: &AdminCap) {
        assert!(admin.vault_id == object::id(v), EUnauthorized);
    }

    fun bps_mul(amount: u64, bps: u64): u64 {
        if (bps == 0) return 0;
        option::destroy_some(math::mul_div(amount, bps, BPS, rounding::down()))
    }

    // === Accessors ===

    public fun total_assets<T>(v: &Vault<T>): u64 { balance::value(&v.assets) }
    public fun total_shares<T>(v: &Vault<T>): u64 { v.total_shares }
    public fun shares_of<T>(r: &ShareReceipt<T>): u64 { r.shares }
    public fun accrued_fees<T>(v: &Vault<T>): u64 { balance::value(&v.accrued_fees) }
    public fun is_paused<T>(v: &Vault<T>): bool { v.paused }
    public fun deposit_cap<T>(v: &Vault<T>): u64 { v.deposit_cap }

    public fun convert_to_shares<T>(v: &Vault<T>, assets: u64): u64 {
        option::destroy_some(math::mul_div(assets, effective_shares(v), effective_assets(v), rounding::down()))
    }

    public fun convert_to_assets<T>(v: &Vault<T>, shares: u64): u64 {
        option::destroy_some(math::mul_div(shares, effective_assets(v), effective_shares(v), rounding::down()))
    }

    public fun exchange_rate<T>(v: &Vault<T>): (u64, u64) {
        (effective_assets(v), effective_shares(v))
    }

    // === Core lifecycle ===

    public fun create<T>(fee_bps: u64, deposit_cap: u64, ctx: &mut TxContext): AdminCap {
        assert!(fee_bps <= MAX_FEE_BPS, EFeeTooHigh);
        let vault = Vault<T> {
            id: object::new(ctx),
            assets: balance::zero(),
            total_shares: 0,
            performance_fee_bps: fee_bps,
            accrued_fees: balance::zero(),
            deposit_cap,
            paused: false,
            cumulative_deposited: 0,
            cumulative_withdrawn: 0,
        };
        let vault_id = object::id(&vault);
        transfer::share_object(vault);
        AdminCap { id: object::new(ctx), vault_id }
    }

    public fun deposit<T>(
        v: &mut Vault<T>,
        coin: Coin<T>,
        min_shares: u64,
        ctx: &mut TxContext,
    ): ShareReceipt<T> {
        assert!(!v.paused, EPaused);
        let amount = coin::value(&coin);
        assert!(amount > 0, EZeroAmount);
        if (v.deposit_cap > 0) {
            assert!(balance::value(&v.assets) + amount <= v.deposit_cap, EDepositCapExceeded);
        };

        let shares = convert_to_shares(v, amount);
        assert!(shares >= min_shares, ESlippage);
        assert!(shares > 0, EZeroAmount);

        balance::join(&mut v.assets, coin::into_balance(coin));
        v.total_shares = v.total_shares + shares;
        v.cumulative_deposited = v.cumulative_deposited + (amount as u128);

        event::emit(Deposited {
            vault_id: object::id(v), user: ctx.sender(), assets: amount, shares,
        });

        ShareReceipt { id: object::new(ctx), vault_id: object::id(v), shares }
    }

    public fun withdraw<T>(
        v: &mut Vault<T>,
        receipt: ShareReceipt<T>,
        min_assets: u64,
        ctx: &mut TxContext,
    ): Coin<T> {
        assert!(!v.paused, EPaused);
        let ShareReceipt { id, vault_id: _, shares } = receipt;
        object::delete(id);
        assert!(shares > 0, EZeroAmount);
        assert!(shares <= v.total_shares, EInsufficientShares);

        let assets_out = convert_to_assets(v, shares);
        assert!(assets_out >= min_assets, ESlippage);

        v.total_shares = v.total_shares - shares;
        v.cumulative_withdrawn = v.cumulative_withdrawn + (assets_out as u128);

        event::emit(Withdrawn {
            vault_id: object::id(v), user: ctx.sender(), shares, assets: assets_out,
        });

        coin::from_balance(balance::split(&mut v.assets, assets_out), ctx)
    }

    public fun inject_yield<T>(v: &mut Vault<T>, admin: &AdminCap, yield_coin: Coin<T>) {
        assert_admin(v, admin);
        let gross = coin::value(&yield_coin);
        assert!(gross > 0, EZeroAmount);
        let mut bal = coin::into_balance(yield_coin);

        let fee = bps_mul(gross, v.performance_fee_bps);
        if (fee > 0) {
            balance::join(&mut v.accrued_fees, balance::split(&mut bal, fee));
        };

        let net = balance::value(&bal);
        balance::join(&mut v.assets, bal);
        event::emit(YieldInjected { vault_id: object::id(v), gross, fee, net });
    }

    // === Share management ===

    public fun merge<T>(a: ShareReceipt<T>, b: ShareReceipt<T>, ctx: &mut TxContext): ShareReceipt<T> {
        assert!(a.vault_id == b.vault_id, EVaultMismatch);
        let vault_id = a.vault_id;
        let total = a.shares + b.shares;
        let ShareReceipt { id, .. } = a; object::delete(id);
        let ShareReceipt { id, .. } = b; object::delete(id);
        ShareReceipt { id: object::new(ctx), vault_id, shares: total }
    }

    public fun split<T>(
        receipt: &mut ShareReceipt<T>,
        amount: u64,
        ctx: &mut TxContext,
    ): ShareReceipt<T> {
        assert!(amount > 0 && amount < receipt.shares, EInsufficientShares);
        receipt.shares = receipt.shares - amount;
        ShareReceipt { id: object::new(ctx), vault_id: receipt.vault_id, shares: amount }
    }

    // === Admin ===

    public fun collect_fees<T>(v: &mut Vault<T>, admin: &AdminCap, ctx: &mut TxContext): Coin<T> {
        assert_admin(v, admin);
        let amount = balance::value(&v.accrued_fees);
        event::emit(FeeCollected { vault_id: object::id(v), amount });
        coin::from_balance(balance::split(&mut v.accrued_fees, amount), ctx)
    }

    public fun set_deposit_cap<T>(v: &mut Vault<T>, admin: &AdminCap, cap: u64) {
        assert_admin(v, admin);
        v.deposit_cap = cap;
    }

    public fun set_paused<T>(v: &mut Vault<T>, admin: &AdminCap, paused: bool) {
        assert_admin(v, admin);
        v.paused = paused;
    }

    public fun update_fee<T>(v: &mut Vault<T>, admin: &AdminCap, new_bps: u64) {
        assert_admin(v, admin);
        assert!(new_bps <= MAX_FEE_BPS, EFeeTooHigh);
        v.performance_fee_bps = new_bps;
    }

    #[test_only]
    public fun destroy_admin(cap: AdminCap) {
        let AdminCap { id, .. } = cap; object::delete(id);
    }

    #[test_only]
    public fun destroy_receipt<T>(r: ShareReceipt<T>) {
        let ShareReceipt { id, .. } = r; object::delete(id);
    }
}
