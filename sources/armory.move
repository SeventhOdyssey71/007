/// Armory — flash loan provider with hot-potato receipt pattern.
/// Borrow-and-repay must happen atomically within a single PTB.
module agent007::armory {
    use sui::coin::{Self, Coin};
    use sui::balance::{Self, Balance};
    use sui::event;

    use openzeppelin_math::u64 as math;
    use openzeppelin_math::rounding;

    const EZeroAmount: u64 = 0;
    const ERepaymentInsufficient: u64 = 1;
    const EUnauthorized: u64 = 2;
    const EFeeTooHigh: u64 = 3;
    const EInsufficientReserve: u64 = 4;
    const EWrongLender: u64 = 5;

    const MAX_FEE_BPS: u64 = 100;
    const BPS: u64 = 10000;

    public struct LenderAdminCap has key, store {
        id: UID,
        lender_id: ID,
    }

    public struct FlashLender<phantom T> has key {
        id: UID,
        reserve: Balance<T>,
        fee_bps: u64,
        total_fees_earned: u64,
        total_volume: u128,
    }

    /// Hot potato — no abilities. Must be consumed by repay().
    public struct FlashReceipt<phantom T> {
        lender_id: ID,
        principal: u64,
        repay_amount: u64,
    }

    public struct FlashBorrowed has copy, drop { lender_id: ID, amount: u64, fee: u64 }
    public struct FlashRepaid has copy, drop { lender_id: ID, repaid: u64 }
    public struct ReserveDeposited has copy, drop { lender_id: ID, amount: u64 }
    public struct ReserveWithdrawn has copy, drop { lender_id: ID, amount: u64 }

    // === Accessors ===

    public fun available<T>(l: &FlashLender<T>): u64 { balance::value(&l.reserve) }
    public fun total_fees_earned<T>(l: &FlashLender<T>): u64 { l.total_fees_earned }
    public fun total_volume<T>(l: &FlashLender<T>): u128 { l.total_volume }
    public fun fee_bps<T>(l: &FlashLender<T>): u64 { l.fee_bps }
    public fun repay_amount<T>(r: &FlashReceipt<T>): u64 { r.repay_amount }

    // === Core ===

    public fun create<T>(coin: Coin<T>, fee_bps: u64, ctx: &mut TxContext): LenderAdminCap {
        assert!(fee_bps <= MAX_FEE_BPS, EFeeTooHigh);
        let lender = FlashLender<T> {
            id: object::new(ctx),
            reserve: coin::into_balance(coin),
            fee_bps,
            total_fees_earned: 0,
            total_volume: 0,
        };
        let lender_id = object::id(&lender);
        transfer::share_object(lender);
        LenderAdminCap { id: object::new(ctx), lender_id }
    }

    public fun borrow<T>(
        lender: &mut FlashLender<T>,
        amount: u64,
        ctx: &mut TxContext,
    ): (Coin<T>, FlashReceipt<T>) {
        assert!(amount > 0, EZeroAmount);
        assert!(balance::value(&lender.reserve) >= amount, EInsufficientReserve);

        let fee = option::destroy_some(
            math::mul_div(amount, lender.fee_bps, BPS, rounding::up())
        );

        let coin = coin::from_balance(balance::split(&mut lender.reserve, amount), ctx);
        let receipt = FlashReceipt<T> {
            lender_id: object::id(lender),
            principal: amount,
            repay_amount: amount + fee,
        };

        event::emit(FlashBorrowed { lender_id: object::id(lender), amount, fee });
        (coin, receipt)
    }

    public fun repay<T>(
        lender: &mut FlashLender<T>,
        receipt: FlashReceipt<T>,
        payment: Coin<T>,
    ) {
        let FlashReceipt { lender_id, principal, repay_amount } = receipt;
        assert!(lender_id == object::id(lender), EWrongLender);
        let paid = coin::value(&payment);
        assert!(paid >= repay_amount, ERepaymentInsufficient);

        lender.total_fees_earned = lender.total_fees_earned + (paid - principal);
        lender.total_volume = lender.total_volume + (principal as u128);
        balance::join(&mut lender.reserve, coin::into_balance(payment));

        event::emit(FlashRepaid { lender_id, repaid: paid });
    }

    // === Admin ===

    public fun deposit_reserve<T>(lender: &mut FlashLender<T>, admin: &LenderAdminCap, coin: Coin<T>) {
        assert!(admin.lender_id == object::id(lender), EUnauthorized);
        let amount = coin::value(&coin);
        balance::join(&mut lender.reserve, coin::into_balance(coin));
        event::emit(ReserveDeposited { lender_id: object::id(lender), amount });
    }

    public fun withdraw_reserve<T>(
        lender: &mut FlashLender<T>,
        admin: &LenderAdminCap,
        amount: u64,
        ctx: &mut TxContext,
    ): Coin<T> {
        assert!(admin.lender_id == object::id(lender), EUnauthorized);
        assert!(amount <= balance::value(&lender.reserve), EInsufficientReserve);
        event::emit(ReserveWithdrawn { lender_id: object::id(lender), amount });
        coin::from_balance(balance::split(&mut lender.reserve, amount), ctx)
    }

    public fun update_fee<T>(lender: &mut FlashLender<T>, admin: &LenderAdminCap, new_bps: u64) {
        assert!(admin.lender_id == object::id(lender), EUnauthorized);
        assert!(new_bps <= MAX_FEE_BPS, EFeeTooHigh);
        lender.fee_bps = new_bps;
    }

    #[test_only]
    public fun destroy_admin(cap: LenderAdminCap) {
        let LenderAdminCap { id, .. } = cap; object::delete(id);
    }
}
