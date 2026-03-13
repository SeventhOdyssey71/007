/// Dead Drop — milestone-based escrow for covert agent task payments.
/// Principal deposits funds with a milestone schedule (percentages summing to 100%).
/// Funds unlock per-milestone as the principal approves.
/// Agent claims unlocked funds. Principal reclaims unreleased funds after deadline.
module agent007::dead_drop {
    use sui::coin::{Self, Coin};
    use sui::balance::{Self, Balance};
    use sui::event;
    use sui::clock::Clock;

    use openzeppelin_math::u64 as math;
    use openzeppelin_math::rounding;

    const EUnauthorized: u64 = 0;
    const EZeroAmount: u64 = 1;
    const EDeadlinePassed: u64 = 2;
    const EDeadlineNotPassed: u64 = 3;
    const EAllMilestonesComplete: u64 = 4;
    const ENothingToClaim: u64 = 5;
    const EBadMilestones: u64 = 6;
    const ENotAgent: u64 = 7;
    const EFinalized: u64 = 8;

    const BPS: u64 = 10000;

    public struct Escrow<phantom T> has key {
        id: UID,
        balance: Balance<T>,
        total_amount: u64,
        principal: address,
        agent: address,
        deadline_ms: u64,
        milestones_bps: vector<u64>,
        milestones_approved: u64,
        released: u64,
        claimed: u64,
        finalized: bool,
    }

    public struct EscrowCreated has copy, drop {
        escrow_id: ID, principal: address, agent: address,
        amount: u64, deadline_ms: u64, num_milestones: u64,
    }
    public struct MilestoneApproved has copy, drop { escrow_id: ID, milestone: u64, released: u64 }
    public struct AgentClaimed has copy, drop { escrow_id: ID, amount: u64 }
    public struct PrincipalReclaimed has copy, drop { escrow_id: ID, amount: u64 }

    public fun create<T>(
        coin: Coin<T>,
        agent: address,
        deadline_ms: u64,
        milestones_bps: vector<u64>,
        clock: &Clock,
        ctx: &mut TxContext,
    ) {
        let amount = coin::value(&coin);
        assert!(amount > 0, EZeroAmount);
        assert!(deadline_ms > clock.timestamp_ms(), EDeadlinePassed);

        let num = vector::length(&milestones_bps);
        let mut sum = 0u64;
        let mut i = 0;
        while (i < num) {
            sum = sum + *vector::borrow(&milestones_bps, i);
            i = i + 1;
        };
        assert!(sum == BPS, EBadMilestones);

        let principal = ctx.sender();
        let escrow = Escrow<T> {
            id: object::new(ctx),
            balance: coin::into_balance(coin),
            total_amount: amount,
            principal,
            agent,
            deadline_ms,
            milestones_bps,
            milestones_approved: 0,
            released: 0,
            claimed: 0,
            finalized: false,
        };
        event::emit(EscrowCreated {
            escrow_id: object::id(&escrow), principal, agent, amount, deadline_ms, num_milestones: num,
        });
        transfer::share_object(escrow);
    }

    public fun approve_milestone<T>(e: &mut Escrow<T>, clock: &Clock, ctx: &mut TxContext) {
        assert!(ctx.sender() == e.principal, EUnauthorized);
        assert!(!e.finalized, EFinalized);
        assert!(clock.timestamp_ms() <= e.deadline_ms, EDeadlinePassed);
        let n = vector::length(&e.milestones_bps);
        assert!(e.milestones_approved < n, EAllMilestonesComplete);

        let bps = *vector::borrow(&e.milestones_bps, e.milestones_approved);
        e.milestones_approved = e.milestones_approved + 1;

        let release = if (e.milestones_approved == n) {
            // Last milestone: release everything remaining (absorbs rounding dust)
            e.total_amount - e.released
        } else {
            option::destroy_some(math::mul_div(e.total_amount, bps, BPS, rounding::down()))
        };

        e.released = e.released + release;
        event::emit(MilestoneApproved {
            escrow_id: object::id(e), milestone: e.milestones_approved, released: release,
        });
    }

    public fun claim<T>(e: &mut Escrow<T>, ctx: &mut TxContext): Coin<T> {
        assert!(ctx.sender() == e.agent, ENotAgent);
        let amount = e.released - e.claimed;
        assert!(amount > 0, ENothingToClaim);
        e.claimed = e.claimed + amount;
        event::emit(AgentClaimed { escrow_id: object::id(e), amount });
        coin::from_balance(balance::split(&mut e.balance, amount), ctx)
    }

    public fun reclaim<T>(e: &mut Escrow<T>, clock: &Clock, ctx: &mut TxContext): Coin<T> {
        assert!(ctx.sender() == e.principal, EUnauthorized);
        assert!(clock.timestamp_ms() > e.deadline_ms, EDeadlineNotPassed);
        assert!(!e.finalized, EFinalized);

        let unreleased = e.total_amount - e.released;
        assert!(unreleased > 0, ENothingToClaim);
        e.finalized = true;

        event::emit(PrincipalReclaimed { escrow_id: object::id(e), amount: unreleased });
        coin::from_balance(balance::split(&mut e.balance, unreleased), ctx)
    }

    // === Accessors ===

    public fun total_amount<T>(e: &Escrow<T>): u64 { e.total_amount }
    public fun released<T>(e: &Escrow<T>): u64 { e.released }
    public fun claimed<T>(e: &Escrow<T>): u64 { e.claimed }
    public fun claimable<T>(e: &Escrow<T>): u64 { e.released - e.claimed }
    public fun milestones_approved<T>(e: &Escrow<T>): u64 { e.milestones_approved }
    public fun total_milestones<T>(e: &Escrow<T>): u64 { vector::length(&e.milestones_bps) }
    public fun is_finalized<T>(e: &Escrow<T>): bool { e.finalized }
}
