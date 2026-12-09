---
title: Why the average lies: what DDIA taught me about performance
slug: ddia-performance-timelines-percentiles
excerpt: How a social network builds your home timeline, why servers slow down suddenly near full load, how retries can keep a system down, and why p99 tells you more than the average. With quizzes, small calculations and examples from my perfume shop.
tags: ddia, systemdesign, performance, backend
published: https://www.amratallah.space/blog/ddia-performance-timelines-percentiles (2026-12-09)
---

This is the third post in my series on _Designing Data-Intensive Applications_ (DDIA, 2nd edition) by Martin Kleppmann. The [last post](/blog/ddia-oltp-olap-source-of-truth) covered the start of chapter 1. Today I read the first part of chapter 2, which is about [[nonfunctional requirements|المتطلبات غير الوظيفية]]: not _what_ a system does, but _how well_ it does it.

The chapter makes this concrete with two things: a case study about a social network, and a careful way to talk about speed. Both changed how I look at my own perfume shop. There are quizzes and small calculations along the way, so grab a pen.

## Two kinds of requirements

Every app has two lists.

- **Functional requirements** say what the system does: a user can publish a post, follow someone, place an order.
- **Nonfunctional requirements** say how well it does it: fast, secure, reliable, legal, easy to change.

The second list is often never written down, because it feels obvious. But an app that is very slow, or goes down every evening, might as well not exist. And "it should be fast" is not a requirement anyone can test.

> [!TIP]
> A useful requirement has four parts: a **metric**, a **target**, the **conditions**, and **where it's measured**. For example: "95% of product-page loads finish in under 0.5 s, with 300 people on the site, measured in the user's browser." Now you can check it.

## The case study: a home timeline

Imagine building a service like X (Twitter). Users publish posts and follow other users. The [[home timeline|الصفحة الرئيسية للمستخدم]] shows the newest posts from everyone you follow.

The book uses these numbers:

- 500 million posts per day, which is about **5,700 posts per second** on average.
- Peaks of about **150,000 posts per second** during special moments.
- An average user follows **200** people and has **200** followers.
- A very wide spread: most people have a few followers, a few celebrities have over 100 million.

### The obvious design

Three tables: `users`, `posts` and `follows`. When someone opens their timeline, run one query:

```sql
SELECT posts.*, users.*
FROM posts
JOIN follows ON posts.sender_id = follows.followee_id
JOIN users   ON posts.sender_id = users.id
WHERE follows.follower_id = current_user
ORDER BY posts.timestamp DESC
LIMIT 1000;
```

In words: find everyone I follow, fetch their recent posts, sort by time, keep the newest 1,000. It's correct, and it's what most of us would write first.

### Where it breaks

Posts should appear quickly, say within 5 seconds. The simplest way is [[polling|السؤال المتكرر]]: every app asks the server every 5 seconds, "anything new?"

Let's do the maths:

1. 10 million users are online at the same time.
2. Each polls every 5 seconds: 10,000,000 / 5 = **2 million queries per second**.
3. Each query looks up recent posts from about 200 people: 2,000,000 × 200 = **400 million lookups per second**.

That's the _average_ user. Someone who follows 20,000 accounts makes a much heavier query.

> [!KEY]
> Indexes make each lookup fast, but they don't reduce the _number_ of lookups. The problem isn't one slow query. It's the same expensive work, repeated millions of times, mostly finding nothing new.

```quiz
If every app polls every 10 seconds instead of every 5, what happens to the lookups per second?
- [x] They halve
- [ ] They stay the same
- [ ] They double
> Half the queries means half the work. The price is that new posts show up later.
```

## The fix: do the work once, when the post is written

Compare the two sides: about 5,700 posts are written per second, but timelines are read millions of times per second. When reads outnumber writes this much, move the work from read time to write time.

The idea is a mailbox per user:

1. Someone publishes a post. Save it in `posts`.
2. In the background, find all their followers.
3. Put the new post's id at the top of each follower's timeline.
4. When a user opens the app, their timeline is already there. One read.

This precomputed result is called a [[materialized view|نتيجة محسوبة مسبقًا ومحفوظة]], and the process of keeping it up to date is called [[materialization|الحساب المسبق]]. The extra writes are called [[fan-out|تضاعف الطلب الواحد لطلبات كتير]]: one post becomes 200 writes.

```text
writes per second = 5,700 posts × 200 followers ≈ 1,140,000
before: 400,000,000 lookups per second
```

About a million writes a second is a lot, but it's hundreds of times less work than before. And when a spike comes, the deliveries can wait in a queue. Posts appear a little later, but opening the app stays fast, because timelines are already stored.

### The celebrity problem

There's a catch. A celebrity with 100 million followers turns **one** post into **100 million** writes. Two special cases:

- **Someone who follows a huge number of very active accounts.** Their timeline gets more writes than they could ever read. It's fine to drop some and show a sample.
- **A celebrity posts.** You can't drop those. Instead, store celebrity posts separately and **merge them in at read time**.

So the real answer is a mix: precompute for normal users, merge celebrities on read. Engineers at Twitter described a design like this in public talks around 2012.

> [!NOTE]
> This connects to the last post. The precomputed timeline is [[derived data|بيانات مشتقة]]: if it's lost, you can rebuild it from the `posts` table, which stays the source of truth.

```quiz
Why don't celebrity posts get copied into every follower's timeline?
- [ ] Their posts are longer
- [x] One post would become millions of writes
- [ ] Nobody reads them
> So they're stored once and merged in when a follower opens the app.
```

### In my shop

My perfume shop is tiny compared with a social network, but the same question shows up. Imagine a "best sellers this month" box on the home page:

- **Work on read:** every page view runs a query that scans and groups this month's orders.
- **Work on write:** recompute the list every few minutes and store it. Every page view reads one small row.

If the box is viewed thousands of times a day and sales change slowly, the second option wins easily, and a few minutes of delay doesn't matter to anyone.

```deepdive When is precomputing the wrong choice?
Precomputing pays off when reads are far more common than writes. Flip the ratio and it becomes waste. A logging system that writes millions of events per second and is read only when something breaks should do its work at read time.

It also costs freshness. A materialized result is a copy, so it can lag behind the source by a few seconds. For a best-sellers box that's fine. For a stock count at checkout, it isn't: there you read the source.
```

## Two numbers for "fast"

The second half of the reading is about describing performance properly. There are two different numbers, and they answer different questions.

- [[Response time|وقت الرد]]: how long a user waited, from sending a request to getting the answer.
- [[Throughput|عدد الطلبات اللي بتخلص في الثانية]]: how many requests (or how much data) the system handles per second.

In the case study, posts per second is throughput, and how long a timeline takes to load is response time. Users feel response time. Throughput decides how many servers you need, which means how much you pay.

### Why servers slow down suddenly

The two numbers are connected, and not in a straight line. Picture a supermarket cashier:

- If customers arrive slowly, nobody waits.
- If they arrive almost as fast as the cashier can work, the line grows, and every small burst makes it longer, because there's never a quiet moment to catch up.

The cashier didn't get slower. The waiting did. This waiting is called [[queueing|الانتظار في الطابور]]. The simplest queueing model puts numbers on it:

```text
R = S / (1 − ρ)       S = service time, ρ = utilization

S = 10 ms
ρ = 50%  →  R =  20 ms
ρ = 80%  →  R =  50 ms
ρ = 90%  →  R = 100 ms
ρ = 95%  →  R = 200 ms
```

From 50% to 95% busy, the load grew by less than double, and response time grew **ten times**. Real systems don't follow this formula exactly, but the shape is always the same: flat for a long time, then a steep wall near maximum throughput. The book has a graph with exactly this shape.

> [!KEY]
> A server running at 90% isn't "well used". It's one burst away from long queues. For pages that users wait on, keep real headroom.

```quiz
Service time is 20 ms and the server is 75% busy. In the simple model, what's the response time?
- [ ] 20 ms
- [x] 80 ms
- [ ] 27 ms
> R = 20 / (1 − 0.75) = 20 / 0.25 = 80 ms.
```

## When an overloaded system won't recover

This part is a side box in the book, but I think it's one of the most practical pages so far.

When a system is close to overload, it can fall into a loop:

1. The server gets slow because of a traffic spike.
2. Clients wait, give up ([[timeout|انتهاء وقت الانتظار]]), and send the request again.
3. Now there are even more requests, so the server gets slower.
4. More clients time out and retry, and so on.

This is a [[retry storm|موجة إعادة محاولات]]. The scary part: the original spike can end, and the system **stays down**, because the retries alone are enough to keep it overloaded. This is called a [[metastable failure|انهيار بيفضل مستمر بعد ما سببه يروح]], and often the only way out is to restart things or cut the load by hand.

Retries also multiply across layers:

```text
3 layers, each makes 1 attempt + 3 retries = 4 attempts
worst case at the bottom: 4 × 4 × 4 = 64 requests per user request
```

The bottom service gets 64 times the load exactly when it's weakest.

### How to protect yourself

On the client side:

- [[Exponential backoff|انتظار بيكبر بعد كل محاولة فاشلة]] with a random part ([[jitter|تفاوت عشوائي]]): wait 200 ms, then 400, then 800, plus a bit of randomness, so thousands of clients don't come back at the same moment.
- A [[circuit breaker|قاطع]]: if a service keeps failing, stop calling it for a while and fail fast.
- A retry budget (a [[token bucket|رصيد محدود من المحاولات]]): only a limited number of retries, refilled over time.

On the server side:

- [[Load shedding|رفض جزء من الطلبات بدري]]: reject some requests early, before the server drowns. A fast "busy, try later" is better than a slow failure.
- [[Backpressure|إن السيرفر يطلب من اللي بيبعت يهدّي]]: tell clients to slow down.

At work I write .NET, and Microsoft's resilience library has all of this built in:

```csharp
builder.Services.AddHttpClient<ShippingClient>()
    .AddResilienceHandler("shipping", b =>
    {
        b.AddTimeout(TimeSpan.FromSeconds(2));
        b.AddRetry(new HttpRetryStrategyOptions
        {
            MaxRetryAttempts = 2,
            BackoffType = DelayBackoffType.Exponential,
            UseJitter = true
        });
        b.AddCircuitBreaker(new HttpCircuitBreakerStrategyOptions());
    });
```

> [!WARNING]
> Only retry operations that are safe to repeat. Retrying "charge this card" without an idempotency key can charge the customer twice.

## Where the time actually goes

The book separates words that we usually mix up:

- **Response time** is what the client sees: everything, end to end.
- [[Service time|وقت الشغل الفعلي]] is how long the server actively works on the request.
- [[Queueing delay|وقت الانتظار]] is time spent waiting for a free CPU, or waiting in a buffer.
- [[Latency|أي وقت الطلب فيه مستني]] is any time the request is waiting and not being processed. [[Network latency|وقت السفر على الشبكة]] is time spent travelling.

Here's an example of how they can add up:

```text
network to server     40 ms
waiting in queue     120 ms
service time          15 ms
network back          40 ms
--------------------------
user waited          215 ms    (server logs say: 15 ms)
```

If you only look at server logs, everything looks great. That's why the book says to measure response time **on the client side**.

The same request can also take a different time every time you send it: a context switch, a lost network packet that has to be resent, a garbage collection pause, a page fault that reads from disk. And a few heavy requests can block the light ones behind them. This is called [[head-of-line blocking|طلب بطيء في الأول بيعطّل اللي وراه]].

```deepdive A load-testing trap: coordinated omission
Gil Tene described a common flaw in load-testing tools. Many tools send a request and wait for the answer before sending the next. When the server stalls for two seconds, the tool stops sending, so it records **one** slow request instead of the hundreds that real users would have sent during those two seconds, and that would all have waited.

The result: high percentiles look much better than reality. A good load test sends requests on a fixed schedule, whether or not the server keeps up.
```

## Why the average lies

Since response time varies, it isn't one number. It's a distribution. Here are 10 requests, in milliseconds:

```text
40, 50, 60, 70, 80, 90, 100, 120, 200, 3000
```

- The [[mean|المتوسط]] is 3,810 / 10 = **381 ms**. Nine out of ten users were much faster than that. Nobody actually waited 381 ms.
- The [[median|الوسيط]] is between the 5th and 6th values: **85 ms**. Half the users were faster, half slower. This is the typical experience.

The mean is still useful for estimating capacity: mean × requests = total work. But it doesn't tell you how many users had a bad time.

### Percentiles

Sort the times and read off a position. That's a [[percentile|نسبة مئوية من الطلبات]].

- **p50** (the median): half of requests are faster.
- **p95**: 95 in 100 are faster; 5 in 100 take this long or longer.
- **p99**: 1 in 100 is slower.
- **p999**: 1 in 1,000 is slower.

To find one by hand: sort n values, then p95 is the value at position ceil(0.95 × n). With 200 values, that's the 190th.

```quiz
Your p99 is 2 seconds. What does that mean?
- [ ] Every request takes 2 seconds
- [x] 1 in 100 requests takes 2 seconds or more
- [ ] The average is 2 seconds
> The other 99 are faster than 2 seconds.
```

## Why the slowest 1% matters

The slow end of the distribution is called the [[tail latency|وقت الرد عند أبطأ الطلبات]]. It's tempting to ignore it. Two reasons not to:

**1. The slow requests may belong to your best customers.** Amazon's Dynamo paper (2007) described targets at the 99.9th percentile. The book explains why: customers with the slowest requests often have the most data on their account, because they've bought the most. Going further, to the 99.99th percentile, was judged too expensive for the benefit, because those delays are mostly random and outside your control.

**2. Pages call many services.** If one page waits for many backend calls, it's only as fast as the slowest one, even when the calls run in parallel. If each call is slow 1% of the time:

```text
P(at least one slow call) = 1 − 0.99^n
n = 10   → about 10% of page loads
n = 100  → about 63% of page loads
```

A "rare" problem in one service becomes the normal experience for users. This is [[tail latency amplification|البطء النادر بيكبر لما الطلبات تكتر]].

A well-known paper from Google, _The Tail at Scale_ (Dean and Barroso, 2013), describes one fix: if a request is slower than usual, send a copy to another server and use whichever answer comes first. It adds only a little load and cuts the tail a lot. (Again: only for operations that are safe to repeat, like reads.)

The book also has a side box on whether speed really affects business. Several famous studies say it does, but the book points out they're not all reliable. For example, the fastest pages on a shop can have the fewest sales, simply because error pages load fastest. The direction is clear; the exact numbers are shaky.

```quiz
A page calls 5 services, and 2% of each one's calls are slow. Roughly what share of page loads is slow?
- [ ] 2%
- [x] About 10%
- [ ] 50%
> 1 − 0.98⁵ ≈ 9.6%.
```

## Turning it into a goal: SLOs and SLAs

Percentiles let you write goals that can be checked.

- A [[service level objective (SLO)|الهدف المطلوب تحقيقه]] is a target. For example: median under 200 ms, p99 under 1 s, and 99.9% of valid requests without errors.
- A [[service level agreement (SLA)|عقد فيه عواقب لو الهدف ما اتحققش]] is a contract that says what happens if you miss it, like a refund.

Each line in the SLO catches something the others miss. A good median can hide a terrible p99, and a service that fails instantly looks very fast if you only measure time.

The flip side of an SLO is an **error budget**:

```text
SLO: 99.9% of requests succeed over 30 days
1,000,000 requests per month → 1,000 failures allowed
as time: 0.001 × 30 × 24 × 60 ≈ 43 minutes
```

While budget is left, ship features. When it's gone, stop and work on stability. Google's SRE book made this idea popular, and I like it because it turns an argument ("is it stable enough?") into a number.

For my shop, a first try could be:

| Journey | Objective |
|---|---|
| Product page | 95% under 0.5 s |
| Checkout | 99.5% successful, each week |
| Admin panel | a lighter target, few people use it |

## How to calculate percentiles (and the classic mistake)

For a dashboard, a common approach is a [[rolling window|فترة بتتحرك مع الوقت]]: every minute, compute the percentiles of the last 10 minutes of requests. The simple way is to keep all the times and sort them. If that's too heavy, there are libraries that approximate percentiles with little memory: HdrHistogram, t-digest, OpenHistogram and DDSketch.

Now the mistake. You have two servers, and each reports its p99:

```text
Server A: 1,000,000 requests, p99 = 100 ms
Server B:       100 requests, p99 = 5,000 ms
Average of the two p99s: 2,550 ms   ← meaningless
```

Server B handled 0.01% of the traffic, so the real combined p99 is still about 100 ms. Averaging gave the tiny server the same weight as the huge one. The same mistake happens over time: you can't average sixty per-minute p99 values to get the hourly p99.

> [!KEY]
> Never average percentiles. Instead, add up [[histograms|جداول بتعدّ الطلبات في كل مدى زمني]]: each server counts how many requests fell into each time range, you sum the counts, then compute the percentile from the total.

```quiz
What should each server report, so you can compute a correct p99 for all of them?
- [ ] Its own p99
- [x] How many requests fell into each time bucket
- [ ] Its average response time
> Counts add up correctly. From them you can compute any percentile you want.
```

## Questions to think about

Try these on your own project:

1. Is there anything your app computes on every request that could be computed once and stored? What freshness would you lose?
2. How busy are your servers or database at peak? How close are you to the wall?
3. Where do you retry today? At how many layers? Is every retried operation safe to repeat?
4. What does your monitoring show: averages, or percentiles? Measured on the server, or by the user?
5. Write one SLO for the most important page in your app. Could you measure it today?

## Flashcards

```flashcards
Functional vs nonfunctional :: Functional is what the system does. Nonfunctional is how well: speed, reliability, security, cost.
Fan-out :: How many requests one request turns into. One post to 200 followers = fan-out of 200.
Materialized view :: A result computed in advance and kept up to date, like a precomputed home timeline.
Celebrity problem :: One post to millions of followers. Fix: store celebrity posts once and merge them at read time.
Response time vs throughput :: Response time is how long one user waited. Throughput is requests handled per second.
Why slowdowns are sudden :: Near maximum throughput, queueing delay grows very fast: R = S / (1 − ρ).
Metastable failure :: A system stays overloaded after the trigger is gone, usually because of retries.
Backoff with jitter :: Wait longer after each failure, plus randomness, so clients don't retry together.
Service time vs response time :: Service time is work on the server. Response time adds network and queueing.
Median (p50) :: Half of requests are faster. Describes the typical user better than the mean.
p99 :: 1 in 100 requests is slower than this.
Tail latency amplification :: With many calls per page, a rare slow call becomes common for users.
SLO vs SLA :: An SLO is a target. An SLA is a contract with consequences if you miss it.
Averaging percentiles :: Meaningless. Add the histograms, then compute the percentile.
```

## What's next

Next I'll read the rest of chapter 2: reliability, scalability and maintainability. My first post in this series was about reliability, so it'll be interesting to compare what I understood then with what the book says now.

If you run a small app, try one thing this week: find out your p95 response time for your most important page, measured from the user's side. I'll do the same for my shop's checkout.
