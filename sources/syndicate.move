/// Syndicate — distributes incoming coins proportionally among
/// configured recipients. Last recipient absorbs rounding dust.
module agent007::syndicate {
    use sui::coin::{Self, Coin};
    use sui::balance;
    use sui::event;

    use openzeppelin_math::u64 as math;
    use openzeppelin_math::rounding;

    const EUnauthorized: u64 = 0;
    const ENoRecipients: u64 = 1;
    const EMismatchedLengths: u64 = 2;
    const EBadShares: u64 = 3;
    const EZeroAmount: u64 = 4;

    const BPS: u64 = 10000;

    public struct SplitterCap has key, store { id: UID, splitter_id: ID }

    public struct Splitter has key {
        id: UID,
        recipients: vector<address>,
        shares_bps: vector<u64>,
        total_distributed: u128,
    }

    public struct Distributed has copy, drop { splitter_id: ID, total: u64 }

    fun validate(recipients: &vector<address>, shares: &vector<u64>) {
        let n = vector::length(recipients);
        assert!(n > 0, ENoRecipients);
        assert!(n == vector::length(shares), EMismatchedLengths);
        let mut sum = 0u64;
        let mut i = 0;
        while (i < n) {
            sum = sum + *vector::borrow(shares, i);
            i = i + 1;
        };
        assert!(sum == BPS, EBadShares);
    }

    public fun create(
        recipients: vector<address>, shares_bps: vector<u64>, ctx: &mut TxContext,
    ): SplitterCap {
        validate(&recipients, &shares_bps);
        let splitter = Splitter {
            id: object::new(ctx),
            recipients,
            shares_bps,
            total_distributed: 0,
        };
        let splitter_id = object::id(&splitter);
        transfer::share_object(splitter);
        SplitterCap { id: object::new(ctx), splitter_id }
    }

    public fun distribute<T>(s: &mut Splitter, coin: Coin<T>, ctx: &mut TxContext) {
        let total = coin::value(&coin);
        assert!(total > 0, EZeroAmount);

        let mut remaining = coin::into_balance(coin);
        let n = vector::length(&s.recipients);
        let mut i = 0;

        while (i < n - 1) {
            let bps = *vector::borrow(&s.shares_bps, i);
            let amount = option::destroy_some(math::mul_div(total, bps, BPS, rounding::down()));
            if (amount > 0) {
                transfer::public_transfer(
                    coin::from_balance(balance::split(&mut remaining, amount), ctx),
                    *vector::borrow(&s.recipients, i),
                );
            };
            i = i + 1;
        };

        // Last recipient gets remainder (always >= their proportional share)
        transfer::public_transfer(
            coin::from_balance(remaining, ctx),
            *vector::borrow(&s.recipients, n - 1),
        );

        s.total_distributed = s.total_distributed + (total as u128);
        event::emit(Distributed { splitter_id: object::id(s), total });
    }

    public fun update_shares(
        s: &mut Splitter, cap: &SplitterCap,
        recipients: vector<address>, shares_bps: vector<u64>,
    ) {
        assert!(cap.splitter_id == object::id(s), EUnauthorized);
        validate(&recipients, &shares_bps);
        s.recipients = recipients;
        s.shares_bps = shares_bps;
    }

    public fun num_recipients(s: &Splitter): u64 { vector::length(&s.recipients) }
    public fun total_distributed(s: &Splitter): u128 { s.total_distributed }

    #[test_only]
    public fun destroy_cap(cap: SplitterCap) {
        let SplitterCap { id, .. } = cap; object::delete(id);
    }
}
