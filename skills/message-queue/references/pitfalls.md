# Common Pitfalls — Message Queues

## 1. Topic / queue / consumer name drift across the XML files (the #1 bug)

**Pitfall:** the topic in `communication.xml` is `acme.orders.order.export` but
`queue_publisher.xml` says `acme.orders.orders.export` (typo), or the `queue` in
`queue_consumer.xml` doesn't match the `destination` in `queue_topology.xml`.

**Why it matters:** there is **no error**. Messages publish successfully to an exchange
that has no binding for that topic, or a consumer drains a queue nothing routes to. The
feature silently does nothing and looks like a "the consumer never runs" mystery.

**Fix:** the SAME `{TopicName}` string must appear in `communication.xml`,
`queue_topology.xml`, `queue_publisher.xml`, and the publisher's `TOPIC` constant. The SAME
`{QueueName}` in `queue_topology.xml` (`destination`) + `queue_consumer.xml` (`queue`). The
SAME `{ConsumerName}` in `queue_consumer.xml` (`name` + handler FQCN) + the consumer class
+ its test. Verify byte-for-byte after substitution — read all wiring points side by side.
Keep the PHP topic literal in a single `TOPIC` class const, never inline.

---

## 2. Non-idempotent consumer

**Pitfall:** delivery is *at least once*. A worker that crashes after the work but before the ack gets
the message again, and the row, the email or the charge happens twice.

**Fix:** guard the side effect in the handler:
- return early when a status flag or `processed_at` says it is done;
- use a unique key with `INSERT … ON DUPLICATE KEY UPDATE`;
- give an external call an idempotency token made from the message.

The consumer unit test asserts that a second delivery of the same message is a no-op.

---

## 3. Poison messages re-queued forever

**Pitfall:** a malformed or permanently-failing message throws on every attempt; the broker
keeps re-queuing it. The consumer is stuck reprocessing the same bad message and never
drains the rest of the queue (head-of-line blocking).

**Fix:** distinguish *retryable* from *un-retryable* failures.
- Un-retryable (bad data, missing referenced entity): catch it, log with the message
  payload, and let it drop — do NOT re-throw, or configure a dead-letter queue (DLQ) so it
  is parked for inspection instead of looping.
- Retryable (transient DB/network error): re-throw so the broker redelivers, ideally with a
  bounded retry count.

Never let an un-recoverable message block the queue indefinitely.

---

## 4. Heavy synchronous work inside the consumer

**Pitfall:** one message carries a whole slow job (image processing, a multi-minute report). It blocks
the worker, and a crash in the middle redelivers all of it.

**Fix:** one small unit of work per message. Pass an **id** and re-load the entity in the handler; for
fan-out publish many small messages. The consumer class only decodes the message and calls the injected
handler.

---

## 5. Serialization mismatch (DTO ↔ topic request)

**Pitfall:** the topic's `request` in `communication.xml` is the interface FQCN, but the
`di.xml` `<preference>` for that interface is missing, or the message model exposes setters
without matching getters. The payload fails to (de)serialize.

**Fix:**
- Always ship the `di.xml` `<preference>` binding the message interface to its model.
- Every field that must round-trip needs a typed **getter** (the serializer reflects over
  getters). A setter-only field is silently dropped.
- Keep payload fields scalar/nullable-scalar; pass ids, not nested entity graphs.

---

## 6. Publishing a bare array instead of the typed DTO

**Pitfall:** `$this->publisher->publish($topic, ['id' => 5])` — an array slips past at
publish time but the consumer's typed `process({EntityName}Interface $message)` cannot
accept it, or the framework cannot map it to the declared `request` type.

**Fix:** build and publish the typed DTO. The topic `request` type and the consumer
parameter type must be the same interface. See `message-dto.md`.

---

## 7. Wrong `connection` or assuming AMQP exists

**Pitfall:** setting `connection="amqp"` on a project with no RabbitMQ broker — the
publish/consume layer throws connection errors at runtime.

**Fix:** default to `connection="db"` (MySQL-backed, no broker needed). Only use `amqp`
after confirming a reachable, configured RabbitMQ. Keep the `connection` value identical
across `queue_publisher.xml`, `queue_topology.xml`, and `queue_consumer.xml`.

---

## 8. Consumer never appears in `queue:consumers:list`

**Pitfall:** after deploy the consumer doesn't show up, so `queue:consumers:start` reports
an unknown consumer.

**Fix:** confirm the file is `etc/queue_consumer.xml` (not `consumer.xml`), the schema URN
is `urn:magento:framework-message-queue:etc/consumer.xsd`, and you ran
`setup:upgrade` + `cache:flush`. See `consumer-runtime.md`.
