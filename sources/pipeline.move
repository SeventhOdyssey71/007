/// Pipeline — linear payment stream. Funds vest continuously over a time window.
/// Recipients claim accumulated amounts at any point. Sender can cancel,
/// returning unvested funds while preserving the recipient's vested portion.
module agent007::pipeline {
    use sui::coin::{Self, Coin};
    use sui::balance::{Self, Balance};
    use sui::event;
    use sui::clock::Clock;

    use openzeppelin_math::u64 as math;
    use openzeppelin_math::rounding;

    const EUnauthorized: u64 = 0;
    const EZeroAmount: u64 = 1;
    const EZeroDuration: u64 = 2;
    const ENothingToClaim: u64 = 3;
    const ENotRecipient: u64 = 4;
    const ECancelled: u64 = 5;

    public struct StreamCap has key, store { id: UID, stream_id: ID }

    public struct Stream<phantom T> has key {
        id: UID,
        balance: Balance<T>,
        total_amount: u64,
        start_ms: u64,
        end_ms: u64,
        claimed: u64,
        recipient: address,
        cancelled: bool,
    }

    public struct StreamCreated has copy, drop {
        stream_id: ID, recipient: address, amount: u64, duration_ms: u64,
    }
    public struct Claimed has copy, drop { stream_id: ID, amount: u64 }
    public struct StreamCancelled has copy, drop {
        stream_id: ID, to_recipient: u64, to_sender: u64,
    }

    public fun vested<T>(s: &Stream<T>, clock: &Clock): u64 {
        if (s.cancelled) return s.claimed;
        let now = clock.timestamp_ms();
        if (now >= s.end_ms) return s.total_amount;
        if (now <= s.start_ms) return 0;
        option::destroy_some(
            math::mul_div(s.total_amount, now - s.start_ms, s.end_ms - s.start_ms, rounding::down())
        )
    }

    public fun claimable<T>(s: &Stream<T>, clock: &Clock): u64 {
        vested(s, clock) - s.claimed
    }

    public fun create<T>(
        coin: Coin<T>, recipient: address, duration_ms: u64, clock: &Clock, ctx: &mut TxContext,
    ): StreamCap {
        let amount = coin::value(&coin);
        assert!(amount > 0, EZeroAmount);
        assert!(duration_ms > 0, EZeroDuration);

        let start = clock.timestamp_ms();
        let stream = Stream<T> {
            id: object::new(ctx),
            balance: coin::into_balance(coin),
            total_amount: amount,
            start_ms: start,
            end_ms: start + duration_ms,
            claimed: 0,
            recipient,
            cancelled: false,
        };
        let stream_id = object::id(&stream);
        event::emit(StreamCreated { stream_id, recipient, amount, duration_ms });
        transfer::share_object(stream);
        StreamCap { id: object::new(ctx), stream_id }
    }

    public fun claim<T>(s: &mut Stream<T>, clock: &Clock, ctx: &mut TxContext): Coin<T> {
        assert!(!s.cancelled, ECancelled);
        assert!(ctx.sender() == s.recipient, ENotRecipient);
        let amount = claimable(s, clock);
        assert!(amount > 0, ENothingToClaim);
        s.claimed = s.claimed + amount;
        event::emit(Claimed { stream_id: object::id(s), amount });
        coin::from_balance(balance::split(&mut s.balance, amount), ctx)
    }

    /// Cancel: vested-unclaimed goes to recipient, unvested returns to sender.
    public fun cancel<T>(
        s: &mut Stream<T>, cap: &StreamCap, clock: &Clock, ctx: &mut TxContext,
    ): (Coin<T>, Coin<T>) {
        assert!(cap.stream_id == object::id(s), EUnauthorized);
        assert!(!s.cancelled, ECancelled);

        let vested_now = vested(s, clock);
        let unclaimed_vested = vested_now - s.claimed;
        let unvested = s.total_amount - vested_now;

        s.cancelled = true;
        s.claimed = vested_now;

        event::emit(StreamCancelled {
            stream_id: object::id(s),
            to_recipient: unclaimed_vested,
            to_sender: unvested,
        });

        (
            coin::from_balance(balance::split(&mut s.balance, unclaimed_vested), ctx),
            coin::from_balance(balance::split(&mut s.balance, unvested), ctx),
        )
    }

    // === Accessors ===

    public fun total_amount<T>(s: &Stream<T>): u64 { s.total_amount }
    public fun claimed_amount<T>(s: &Stream<T>): u64 { s.claimed }
    public fun recipient<T>(s: &Stream<T>): address { s.recipient }
    public fun is_cancelled<T>(s: &Stream<T>): bool { s.cancelled }

    #[test_only]
    public fun destroy_cap(cap: StreamCap) {
        let StreamCap { id, .. } = cap; object::delete(id);
    }
}
