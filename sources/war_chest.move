/// War Chest — programmable treasury for autonomous agents.
/// Principals fund it, issue agent keys with budgets, and set global spending policies.
/// Agents spend within per-key and per-epoch rate limits.
module agent007::war_chest {
    use sui::coin::{Self, Coin};
    use sui::balance::{Self, Balance};
    use sui::event;
    use sui::clock::Clock;

    const EUnauthorized: u64 = 0;
    const EInsufficientBalance: u64 = 1;
    const EExceedsPerTxLimit: u64 = 2;
    const EExceedsEpochLimit: u64 = 3;
    const EExceedsBudget: u64 = 4;
    const EFrozen: u64 = 5;
    const ERevoked: u64 = 6;
    const EZeroAmount: u64 = 7;

    public struct TreasuryCap has key, store { id: UID, treasury_id: ID }

    public struct Treasury<phantom T> has key {
        id: UID,
        balance: Balance<T>,
        max_per_tx: u64,
        max_per_epoch: u64,
        epoch_window_ms: u64,
        epoch_start_ms: u64,
        epoch_spent: u64,
        total_spent: u128,
        frozen: bool,
        blacklist: vector<ID>,
    }

    public struct AgentKey has key, store {
        id: UID,
        treasury_id: ID,
        budget: u64,
        spent: u64,
        label: vector<u8>,
    }

    public struct TreasuryCreated has copy, drop { treasury_id: ID }
    public struct Funded has copy, drop { treasury_id: ID, amount: u64 }
    public struct AgentIssued has copy, drop { treasury_id: ID, agent_id: ID, budget: u64 }
    public struct Spent has copy, drop { treasury_id: ID, agent_id: ID, amount: u64 }
    public struct AgentRevoked has copy, drop { treasury_id: ID, agent_id: ID }

    fun assert_owner<T>(t: &Treasury<T>, cap: &TreasuryCap) {
        assert!(cap.treasury_id == object::id(t), EUnauthorized);
    }

    fun assert_agent<T>(t: &Treasury<T>, agent: &AgentKey) {
        assert!(agent.treasury_id == object::id(t), EUnauthorized);
    }

    fun maybe_reset_epoch<T>(t: &mut Treasury<T>, clock: &Clock) {
        if (t.epoch_window_ms > 0) {
            let now = clock.timestamp_ms();
            if (now >= t.epoch_start_ms + t.epoch_window_ms) {
                t.epoch_start_ms = now;
                t.epoch_spent = 0;
            };
        };
    }

    public fun create<T>(
        max_per_tx: u64,
        max_per_epoch: u64,
        epoch_window_ms: u64,
        clock: &Clock,
        ctx: &mut TxContext,
    ): TreasuryCap {
        let treasury = Treasury<T> {
            id: object::new(ctx),
            balance: balance::zero(),
            max_per_tx,
            max_per_epoch,
            epoch_window_ms,
            epoch_start_ms: clock.timestamp_ms(),
            epoch_spent: 0,
            total_spent: 0,
            frozen: false,
            blacklist: vector::empty(),
        };
        let treasury_id = object::id(&treasury);
        event::emit(TreasuryCreated { treasury_id });
        transfer::share_object(treasury);
        TreasuryCap { id: object::new(ctx), treasury_id }
    }

    public fun fund<T>(t: &mut Treasury<T>, coin: Coin<T>) {
        let amount = coin::value(&coin);
        assert!(amount > 0, EZeroAmount);
        balance::join(&mut t.balance, coin::into_balance(coin));
        event::emit(Funded { treasury_id: object::id(t), amount });
    }

    public fun issue_agent<T>(
        t: &Treasury<T>,
        cap: &TreasuryCap,
        label: vector<u8>,
        budget: u64,
        ctx: &mut TxContext,
    ): AgentKey {
        assert_owner(t, cap);
        let key = AgentKey {
            id: object::new(ctx),
            treasury_id: object::id(t),
            budget,
            spent: 0,
            label,
        };
        event::emit(AgentIssued {
            treasury_id: object::id(t),
            agent_id: object::id(&key),
            budget,
        });
        key
    }

    public fun spend<T>(
        t: &mut Treasury<T>,
        agent: &mut AgentKey,
        amount: u64,
        clock: &Clock,
        ctx: &mut TxContext,
    ): Coin<T> {
        assert!(!t.frozen, EFrozen);
        assert_agent(t, agent);
        assert!(!vector::contains(&t.blacklist, &object::id(agent)), ERevoked);
        assert!(amount > 0, EZeroAmount);
        assert!(balance::value(&t.balance) >= amount, EInsufficientBalance);

        if (t.max_per_tx > 0) {
            assert!(amount <= t.max_per_tx, EExceedsPerTxLimit);
        };
        maybe_reset_epoch(t, clock);
        if (t.max_per_epoch > 0) {
            assert!(t.epoch_spent + amount <= t.max_per_epoch, EExceedsEpochLimit);
        };
        if (agent.budget > 0) {
            assert!(agent.spent + amount <= agent.budget, EExceedsBudget);
        };

        agent.spent = agent.spent + amount;
        t.epoch_spent = t.epoch_spent + amount;
        t.total_spent = t.total_spent + (amount as u128);

        event::emit(Spent {
            treasury_id: object::id(t),
            agent_id: object::id(agent),
            amount,
        });
        coin::from_balance(balance::split(&mut t.balance, amount), ctx)
    }

    // === Admin ===

    public fun revoke<T>(t: &mut Treasury<T>, cap: &TreasuryCap, agent_id: ID) {
        assert_owner(t, cap);
        vector::push_back(&mut t.blacklist, agent_id);
        event::emit(AgentRevoked { treasury_id: object::id(t), agent_id });
    }

    public fun set_frozen<T>(t: &mut Treasury<T>, cap: &TreasuryCap, frozen: bool) {
        assert_owner(t, cap);
        t.frozen = frozen;
    }

    public fun set_limits<T>(
        t: &mut Treasury<T>, cap: &TreasuryCap,
        max_per_tx: u64, max_per_epoch: u64, epoch_window_ms: u64,
    ) {
        assert_owner(t, cap);
        t.max_per_tx = max_per_tx;
        t.max_per_epoch = max_per_epoch;
        t.epoch_window_ms = epoch_window_ms;
    }

    public fun withdraw<T>(t: &mut Treasury<T>, cap: &TreasuryCap, amount: u64, ctx: &mut TxContext): Coin<T> {
        assert_owner(t, cap);
        assert!(balance::value(&t.balance) >= amount, EInsufficientBalance);
        coin::from_balance(balance::split(&mut t.balance, amount), ctx)
    }

    // === Accessors ===

    public fun balance_of<T>(t: &Treasury<T>): u64 { balance::value(&t.balance) }
    public fun total_spent<T>(t: &Treasury<T>): u128 { t.total_spent }
    public fun is_frozen<T>(t: &Treasury<T>): bool { t.frozen }
    public fun agent_budget(a: &AgentKey): u64 { a.budget }
    public fun agent_spent(a: &AgentKey): u64 { a.spent }

    #[test_only]
    public fun destroy_treasury_cap(cap: TreasuryCap) {
        let TreasuryCap { id, .. } = cap; object::delete(id);
    }
    #[test_only]
    public fun destroy_agent_key(key: AgentKey) {
        let AgentKey { id, .. } = key; object::delete(id);
    }
}
