/// Exchange — constant-product AMM with TWAP oracle, fee collection,
/// LP management (mint/burn/split/merge).
module agent007::exchange {
    use sui::coin::{Self, Coin};
    use sui::balance::{Self, Balance};
    use sui::event;
    use sui::clock::Clock;

    use openzeppelin_math::u64 as math;
    use openzeppelin_math::u128 as math128;
    use openzeppelin_math::rounding;

    const EZeroAmount: u64 = 0;
    const EInsufficientLiquidity: u64 = 1;
    const ESlippage: u64 = 2;
    const EUnauthorized: u64 = 3;
    const EFeeTooHigh: u64 = 4;
    const EPoolMismatch: u64 = 5;
    const EInvariantViolation: u64 = 6;
    const EZeroLiquidity: u64 = 7;

    const MAX_FEE_BPS: u64 = 500;
    const BPS: u64 = 10000;
    const PRICE_SCALE: u64 = 1_000_000_000;

    public struct PoolAdminCap has key, store {
        id: UID,
        pool_id: ID,
    }

    public struct Pool<phantom A, phantom B> has key {
        id: UID,
        reserve_a: Balance<A>,
        reserve_b: Balance<B>,
        lp_supply: u64,
        fee_bps: u64,
        last_timestamp_ms: u64,
        price_a_cumulative: u128,
        price_b_cumulative: u128,
    }

    public struct LPReceipt<phantom A, phantom B> has key, store {
        id: UID,
        pool_id: ID,
        lp_amount: u64,
    }

    public struct PriceSnapshot has copy, drop, store {
        timestamp_ms: u64,
        price_a_cumulative: u128,
        price_b_cumulative: u128,
    }

    public struct PoolCreated has copy, drop { pool_id: ID, fee_bps: u64 }
    public struct LiquidityAdded has copy, drop { pool_id: ID, a_added: u64, b_added: u64, lp_minted: u64 }
    public struct LiquidityRemoved has copy, drop { pool_id: ID, a_out: u64, b_out: u64, lp_burned: u64 }
    public struct Swapped has copy, drop { pool_id: ID, a_in: u64, b_in: u64, a_out: u64, b_out: u64 }

    fun update_oracle<A, B>(pool: &mut Pool<A, B>, clock: &Clock) {
        let now = clock.timestamp_ms();
        let elapsed = now - pool.last_timestamp_ms;
        if (elapsed == 0) return;

        let ra = balance::value(&pool.reserve_a);
        let rb = balance::value(&pool.reserve_b);
        if (ra > 0 && rb > 0) {
            let pa = option::destroy_some(math::mul_div(rb, PRICE_SCALE, ra, rounding::down()));
            let pb = option::destroy_some(math::mul_div(ra, PRICE_SCALE, rb, rounding::down()));
            pool.price_a_cumulative = pool.price_a_cumulative + (pa as u128) * (elapsed as u128);
            pool.price_b_cumulative = pool.price_b_cumulative + (pb as u128) * (elapsed as u128);
        };
        pool.last_timestamp_ms = now;
    }

    // === Accessors ===

    public fun reserves<A, B>(p: &Pool<A, B>): (u64, u64) {
        (balance::value(&p.reserve_a), balance::value(&p.reserve_b))
    }
    public fun lp_supply<A, B>(p: &Pool<A, B>): u64 { p.lp_supply }
    public fun lp_amount<A, B>(r: &LPReceipt<A, B>): u64 { r.lp_amount }
    public fun fee_bps<A, B>(p: &Pool<A, B>): u64 { p.fee_bps }

    public fun spot_price_a<A, B>(p: &Pool<A, B>): u64 {
        let (ra, rb) = reserves(p);
        option::destroy_some(math::mul_div(rb, PRICE_SCALE, ra, rounding::down()))
    }

    public fun quote_swap_a<A, B>(p: &Pool<A, B>, amount_in: u64): u64 {
        let (ra, rb) = reserves(p);
        let net_in = option::destroy_some(math::mul_div(amount_in, BPS - p.fee_bps, BPS, rounding::down()));
        option::destroy_some(math::mul_div(rb, net_in, ra + net_in, rounding::down()))
    }

    public fun quote_swap_b<A, B>(p: &Pool<A, B>, amount_in: u64): u64 {
        let (ra, rb) = reserves(p);
        let net_in = option::destroy_some(math::mul_div(amount_in, BPS - p.fee_bps, BPS, rounding::down()));
        option::destroy_some(math::mul_div(ra, net_in, rb + net_in, rounding::down()))
    }

    public fun snapshot<A, B>(pool: &Pool<A, B>): PriceSnapshot {
        PriceSnapshot {
            timestamp_ms: pool.last_timestamp_ms,
            price_a_cumulative: pool.price_a_cumulative,
            price_b_cumulative: pool.price_b_cumulative,
        }
    }

    public fun twap(start: &PriceSnapshot, end: &PriceSnapshot): (u64, u64) {
        let dt = ((end.timestamp_ms - start.timestamp_ms) as u128);
        let twap_a = ((end.price_a_cumulative - start.price_a_cumulative) / dt as u64);
        let twap_b = ((end.price_b_cumulative - start.price_b_cumulative) / dt as u64);
        (twap_a, twap_b)
    }

    // === Pool lifecycle ===

    public fun create_pool<A, B>(
        coin_a: Coin<A>,
        coin_b: Coin<B>,
        fee_bps: u64,
        clock: &Clock,
        ctx: &mut TxContext,
    ): (PoolAdminCap, LPReceipt<A, B>) {
        assert!(fee_bps <= MAX_FEE_BPS, EFeeTooHigh);
        let a = coin::value(&coin_a);
        let b = coin::value(&coin_b);
        assert!(a > 0 && b > 0, EZeroAmount);

        let product = (a as u128) * (b as u128);
        let lp = (math128::sqrt(product, rounding::down()) as u64);
        assert!(lp > 0, EZeroLiquidity);

        let pool = Pool<A, B> {
            id: object::new(ctx),
            reserve_a: coin::into_balance(coin_a),
            reserve_b: coin::into_balance(coin_b),
            lp_supply: lp,
            fee_bps,
            last_timestamp_ms: clock.timestamp_ms(),
            price_a_cumulative: 0,
            price_b_cumulative: 0,
        };

        let pool_id = object::id(&pool);
        event::emit(PoolCreated { pool_id, fee_bps });
        event::emit(LiquidityAdded { pool_id, a_added: a, b_added: b, lp_minted: lp });
        transfer::share_object(pool);

        (
            PoolAdminCap { id: object::new(ctx), pool_id },
            LPReceipt { id: object::new(ctx), pool_id, lp_amount: lp },
        )
    }

    public fun add_liquidity<A, B>(
        pool: &mut Pool<A, B>,
        mut coin_a: Coin<A>,
        mut coin_b: Coin<B>,
        min_lp: u64,
        clock: &Clock,
        ctx: &mut TxContext,
    ): (LPReceipt<A, B>, Coin<A>, Coin<B>) {
        update_oracle(pool, clock);
        let (ra, rb) = reserves(pool);
        let in_a = coin::value(&coin_a);
        let in_b = coin::value(&coin_b);

        let optimal_b = option::destroy_some(math::mul_div(in_a, rb, ra, rounding::up()));
        let (use_a, use_b) = if (optimal_b <= in_b) {
            (in_a, optimal_b)
        } else {
            let optimal_a = option::destroy_some(math::mul_div(in_b, ra, rb, rounding::up()));
            (optimal_a, in_b)
        };

        let lp = option::destroy_some(math::mul_div(use_a, pool.lp_supply, ra, rounding::down()));
        assert!(lp >= min_lp, ESlippage);
        assert!(lp > 0, EZeroLiquidity);

        balance::join(&mut pool.reserve_a, coin::into_balance(coin::split(&mut coin_a, use_a, ctx)));
        balance::join(&mut pool.reserve_b, coin::into_balance(coin::split(&mut coin_b, use_b, ctx)));
        pool.lp_supply = pool.lp_supply + lp;

        event::emit(LiquidityAdded { pool_id: object::id(pool), a_added: use_a, b_added: use_b, lp_minted: lp });

        (
            LPReceipt { id: object::new(ctx), pool_id: object::id(pool), lp_amount: lp },
            coin_a,
            coin_b,
        )
    }

    public fun remove_liquidity<A, B>(
        pool: &mut Pool<A, B>,
        receipt: LPReceipt<A, B>,
        min_a: u64,
        min_b: u64,
        clock: &Clock,
        ctx: &mut TxContext,
    ): (Coin<A>, Coin<B>) {
        update_oracle(pool, clock);
        let LPReceipt { id, pool_id: _, lp_amount } = receipt;
        object::delete(id);
        assert!(lp_amount > 0, EZeroAmount);

        let (ra, rb) = reserves(pool);
        let a_out = option::destroy_some(math::mul_div(lp_amount, ra, pool.lp_supply, rounding::down()));
        let b_out = option::destroy_some(math::mul_div(lp_amount, rb, pool.lp_supply, rounding::down()));
        assert!(a_out >= min_a && b_out >= min_b, ESlippage);

        pool.lp_supply = pool.lp_supply - lp_amount;

        event::emit(LiquidityRemoved { pool_id: object::id(pool), a_out, b_out, lp_burned: lp_amount });

        (
            coin::from_balance(balance::split(&mut pool.reserve_a, a_out), ctx),
            coin::from_balance(balance::split(&mut pool.reserve_b, b_out), ctx),
        )
    }

    // === Swaps ===

    public fun swap_a_for_b<A, B>(
        pool: &mut Pool<A, B>,
        coin_in: Coin<A>,
        min_out: u64,
        clock: &Clock,
        ctx: &mut TxContext,
    ): Coin<B> {
        update_oracle(pool, clock);
        let amount_in = coin::value(&coin_in);
        assert!(amount_in > 0, EZeroAmount);

        let (ra, rb) = reserves(pool);
        let net_in = option::destroy_some(math::mul_div(amount_in, BPS - pool.fee_bps, BPS, rounding::down()));
        let amount_out = option::destroy_some(math::mul_div(rb, net_in, ra + net_in, rounding::down()));
        assert!(amount_out >= min_out, ESlippage);
        assert!(amount_out < rb, EInsufficientLiquidity);

        balance::join(&mut pool.reserve_a, coin::into_balance(coin_in));
        let out = balance::split(&mut pool.reserve_b, amount_out);

        let (new_ra, new_rb) = reserves(pool);
        assert!((new_ra as u128) * (new_rb as u128) >= (ra as u128) * (rb as u128), EInvariantViolation);

        event::emit(Swapped { pool_id: object::id(pool), a_in: amount_in, b_in: 0, a_out: 0, b_out: amount_out });

        coin::from_balance(out, ctx)
    }

    public fun swap_b_for_a<A, B>(
        pool: &mut Pool<A, B>,
        coin_in: Coin<B>,
        min_out: u64,
        clock: &Clock,
        ctx: &mut TxContext,
    ): Coin<A> {
        update_oracle(pool, clock);
        let amount_in = coin::value(&coin_in);
        assert!(amount_in > 0, EZeroAmount);

        let (ra, rb) = reserves(pool);
        let net_in = option::destroy_some(math::mul_div(amount_in, BPS - pool.fee_bps, BPS, rounding::down()));
        let amount_out = option::destroy_some(math::mul_div(ra, net_in, rb + net_in, rounding::down()));
        assert!(amount_out >= min_out, ESlippage);
        assert!(amount_out < ra, EInsufficientLiquidity);

        balance::join(&mut pool.reserve_b, coin::into_balance(coin_in));
        let out = balance::split(&mut pool.reserve_a, amount_out);

        let (new_ra, new_rb) = reserves(pool);
        assert!((new_ra as u128) * (new_rb as u128) >= (ra as u128) * (rb as u128), EInvariantViolation);

        event::emit(Swapped { pool_id: object::id(pool), a_in: 0, b_in: amount_in, a_out: amount_out, b_out: 0 });

        coin::from_balance(out, ctx)
    }

    // === Admin ===

    public fun update_fee<A, B>(pool: &mut Pool<A, B>, admin: &PoolAdminCap, new_bps: u64) {
        assert!(admin.pool_id == object::id(pool), EUnauthorized);
        assert!(new_bps <= MAX_FEE_BPS, EFeeTooHigh);
        pool.fee_bps = new_bps;
    }

    // === LP management ===

    public fun merge_lp<A, B>(
        a: LPReceipt<A, B>, b: LPReceipt<A, B>, ctx: &mut TxContext,
    ): LPReceipt<A, B> {
        assert!(a.pool_id == b.pool_id, EPoolMismatch);
        let pool_id = a.pool_id;
        let total = a.lp_amount + b.lp_amount;
        let LPReceipt { id, .. } = a; object::delete(id);
        let LPReceipt { id, .. } = b; object::delete(id);
        LPReceipt { id: object::new(ctx), pool_id, lp_amount: total }
    }

    public fun split_lp<A, B>(
        receipt: &mut LPReceipt<A, B>, amount: u64, ctx: &mut TxContext,
    ): LPReceipt<A, B> {
        assert!(amount > 0 && amount < receipt.lp_amount, EInsufficientLiquidity);
        receipt.lp_amount = receipt.lp_amount - amount;
        LPReceipt { id: object::new(ctx), pool_id: receipt.pool_id, lp_amount: amount }
    }

    #[test_only]
    public fun destroy_admin(cap: PoolAdminCap) {
        let PoolAdminCap { id, .. } = cap; object::delete(id);
    }

    #[test_only]
    public fun destroy_lp<A, B>(r: LPReceipt<A, B>) {
        let LPReceipt { id, .. } = r; object::delete(id);
    }
}
