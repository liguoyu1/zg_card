-- 交易流水补审计字段：只加可空列，不影响已有数据与写入。
ALTER TABLE "transactions" ADD COLUMN IF NOT EXISTS "balance_before" INTEGER;
ALTER TABLE "transactions" ADD COLUMN IF NOT EXISTS "gold_after" INTEGER;
ALTER TABLE "transactions" ADD COLUMN IF NOT EXISTS "gems_after" INTEGER;
ALTER TABLE "transactions" ADD COLUMN IF NOT EXISTS "amount_cents" INTEGER;
ALTER TABLE "transactions" ADD COLUMN IF NOT EXISTS "currency_code" TEXT;
ALTER TABLE "transactions" ADD COLUMN IF NOT EXISTS "sku" TEXT;
ALTER TABLE "transactions" ADD COLUMN IF NOT EXISTS "order_id" TEXT;
ALTER TABLE "transactions" ADD COLUMN IF NOT EXISTS "is_sandbox" BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE "transactions" ADD COLUMN IF NOT EXISTS "device_id" TEXT;
ALTER TABLE "transactions" ADD COLUMN IF NOT EXISTS "ip_address" TEXT;
ALTER TABLE "transactions" ADD COLUMN IF NOT EXISTS "user_agent" TEXT;
ALTER TABLE "transactions" ADD COLUMN IF NOT EXISTS "client_version" TEXT;
ALTER TABLE "transactions" ADD COLUMN IF NOT EXISTS "anomaly" TEXT;

CREATE INDEX IF NOT EXISTS "transactions_type_created_at_idx" ON "transactions"("type", "created_at");
CREATE INDEX IF NOT EXISTS "transactions_external_id_idx" ON "transactions"("external_id");
CREATE INDEX IF NOT EXISTS "transactions_order_id_idx" ON "transactions"("order_id");
CREATE INDEX IF NOT EXISTS "transactions_anomaly_created_at_idx" ON "transactions"("anomaly", "created_at");
