-- Query/index optimization audit (PostgreSQL)
-- NOTE: Prisma Migrate executes SQL migrations inside a transaction.
-- Therefore this migration uses CREATE INDEX (not CONCURRENTLY).
-- For large/production tables, prefer running the CONCURRENTLY variant manually
-- during a low-traffic window (see audit report / EXPLAIN section).

-- 1) Friendships: cover the "from_user" side of OR predicates used by
--    findAllByUserId / findAcceptedFriendIds / areFriends / findExisting.
--    Existing idx_friendships_to_user(to_user_id,status) covers only half.
CREATE INDEX IF NOT EXISTS idx_friendships_from_user_status
  ON friendships (from_user_id, status);

-- Supports pair lookups / OR-branch planning.
CREATE INDEX IF NOT EXISTS idx_friendships_to_from_status
  ON friendships (to_user_id, from_user_id, status);

-- 2) Messages: hot path is conversation timeline (filter deleted + cleared_at, order by created_at desc,id desc).
--    Partial index matches the active-message predicate and keeps index smaller.
CREATE INDEX IF NOT EXISTS idx_messages_conv_created_active
  ON messages (conversation_id, created_at DESC, id DESC)
  WHERE deleted_at IS NULL;

-- 3) Attachments: message attachment hydration filters deleted_at IS NULL.
CREATE INDEX IF NOT EXISTS idx_attachments_message_active
  ON attachments (message_id, created_at ASC)
  WHERE deleted_at IS NULL;

-- 4) Sessions: connect-pg-simple table is queried by sess->>'userId' (JSON) and expire.
--    Without this, session listing/revocation/lookup degrades to seq scan.
--    NOTE: cannot use partial index `WHERE expire > NOW()` because NOW() is not IMMUTABLE.
CREATE INDEX IF NOT EXISTS idx_sessions_user_expire
  ON sessions ((sess->>'userId'), expire DESC);

-- 5) Password reset tokens: active-token lookup by user_id.
CREATE INDEX IF NOT EXISTS idx_password_reset_tokens_user_active
  ON password_reset_tokens (user_id, created_at DESC)
  WHERE used = FALSE;

-- 6) Users search: ILIKE '%q%' cannot use btree. Enable trigram for prefix/contains search.
--    Requires pg_trgm extension (safe if already installed).
CREATE EXTENSION IF NOT EXISTS pg_trgm;

CREATE INDEX IF NOT EXISTS idx_users_username_trgm
  ON users USING GIN (username gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_users_nickname_trgm
  ON users USING GIN (nickname gin_trgm_ops)
  WHERE nickname IS NOT NULL;

-- 7) Email lookup normalization support (keeps case-insensitive lookup SARGable).
CREATE INDEX IF NOT EXISTS idx_users_email_lower
  ON users (LOWER(email));

-- 8) Conversations: member listing by user with hidden filter.
CREATE INDEX IF NOT EXISTS idx_conv_members_user_visible
  ON conversation_members (user_id, conversation_id)
  WHERE hidden_at IS NULL;

ANALYZE friendships;
ANALYZE messages;
ANALYZE attachments;
ANALYZE sessions;
ANALYZE password_reset_tokens;
ANALYZE users;
ANALYZE conversation_members;
