// Package lease implements leader election on top of a key-value store.
// Every node runs Loop. The node whose id is stored under "leader" with an
// unexpired deadline is the leader and may write to the shared ledger.
package lease

import (
	"context"
	"time"
)

type Record struct {
	Holder   string
	Deadline time.Time
}

// Store is our etcd-like KV client. Get and Put are independent RPCs.
type Store interface {
	Get(ctx context.Context, key string) (Record, bool, error)
	Put(ctx context.Context, key string, r Record) error
}

const TTL = 10 * time.Second

type Node struct {
	ID    string
	Store Store
	Now   func() time.Time
}

// TryAcquire takes the lease if nobody holds an unexpired one.
func (n *Node) TryAcquire(ctx context.Context) (bool, error) {
	cur, ok, err := n.Store.Get(ctx, "leader")
	if err != nil {
		return false, err
	}
	if ok && cur.Holder != n.ID && n.Now().Before(cur.Deadline) {
		return false, nil
	}
	err = n.Store.Put(ctx, "leader", Record{Holder: n.ID, Deadline: n.Now().Add(TTL)})
	return err == nil, err
}

// Renew extends our lease if we still hold it.
func (n *Node) Renew(ctx context.Context) (bool, error) {
	cur, ok, err := n.Store.Get(ctx, "leader")
	if err != nil {
		return false, err
	}
	if !ok || cur.Holder != n.ID {
		return false, nil
	}
	err = n.Store.Put(ctx, "leader", Record{Holder: n.ID, Deadline: n.Now().Add(TTL)})
	return err == nil, err
}

// IsLeader is checked before every ledger write.
func (n *Node) IsLeader(ctx context.Context) bool {
	cur, ok, err := n.Store.Get(ctx, "leader")
	return err == nil && ok && cur.Holder == n.ID && n.Now().Before(cur.Deadline)
}

func (n *Node) Loop(ctx context.Context) {
	t := time.NewTicker(TTL / 3)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
			if n.IsLeader(ctx) {
				_, _ = n.Renew(ctx)
			} else {
				_, _ = n.TryAcquire(ctx)
			}
		}
	}
}
