# Lab 10 Exercise 4: transcript delivery design

Tenzin Namgay, DSO303

## The requirements, as I read them

1. No transcript is served without a valid session token, and the check must not cost an origin request.
2. A corrected transcript stops being served within five minutes, but unchanged transcripts are not fetched again every five minutes.
3. The Dean's office gets a count of refused transcript requests, by faculty.
4. Delivery keeps working if one edge location cannot reach the origin.

## 1. Where each piece of logic runs

| Logic | Where | Why |
| --- | --- | --- |
| Check the session token, lowercase the URI | Lambda@Edge at viewer-request | It has to run before the cache and on every request, cache hits too, otherwise a cached transcript would be served to anyone. Refusing here means a bad request never reaches the origin. |
| Security headers | CloudFront response headers policy, or Lambda@Edge at origin-response | A response headers policy adds HSTS, nosniff, frame options and referrer policy with no code at all. If I keep code, origin-response is right because it runs once per cache miss, not on every request (Step 12). |
| Cache-Control for transcripts | origin-response, or metadata set when the object is uploaded | It decides how long the edge and the browser keep the file, so it belongs with the object, not with each request. |
| Invalidate a corrected transcript | Regional Lambda on S3 ObjectCreated | Nobody is waiting on it, so it does not belong at the edge. It calls CloudFront CreateInvalidation for that one path. |
| Refusal report | Regional, scheduled query over CloudFront logs | It is reporting, not part of answering a viewer. |

On the token check, I would pick between Lambda@Edge and a CloudFront Function based on how the token is signed. CloudFront Functions are much cheaper and faster, but as far as I know their crypto support only covers hashes and HMAC, so they can check an HS256 token with a shared secret but not an RS256 token from an identity provider. Lambda@Edge can do either. I would check the current cloudfront-js-2.0 docs before deciding. I also need to keep the URI lowercasing in the same function as the token check, because CloudFront does not let a CloudFront Function and a Lambda@Edge function sit on the same event type of one cache behaviour.

The token check also has to compare the student id inside the token with the student id in the URI. A valid token for STU-00417 must not open STU-00418's transcript.

## 2. The cache key

The cache key is the URI only, after lowercasing. The URI already holds the student id, so each student's transcript is its own cache entry.

What I would deliberately leave out: the session token, cookies, query strings and User-Agent. A session token is different for every login, so putting it in the key would make every request a cache miss and the cache would be useless. The access decision is made at viewer-request before the cache is even checked, so the cache does not need to know who is asking. This also means I would remove the x-usms-student header from the cache key that I used in Step 15.

## 3. Five minute corrections without fetching every five minutes

These two rules pull against each other, and I see two ways to meet both.

Option A, short edge TTL with revalidation: set s-maxage=300. After five minutes the edge asks S3 again, but with the ETag it already has (a conditional request). If the transcript has not changed, S3 answers 304 Not Modified with no body, so the file is not downloaded again. If it was corrected, the new file comes back. This needs no extra parts, but there is still one small request per object every five minutes.

Option B, long edge TTL with invalidation: set s-maxage to something long, like a day, and have the regional Lambda invalidate the path as soon as a corrected transcript is uploaded. Unchanged transcripts are never fetched again until the long TTL runs out. An invalidation usually takes effect within a few minutes, which should fit the five minute rule, but I would measure it before relying on it.

In both options the browser max-age must be 300 or less, because I cannot invalidate a copy sitting in someone's browser. max-age controls the browser and s-maxage controls the edge, which is why they are different numbers. Note that Step 12 set s-maxage=3600, which only meets the rule if I also add the invalidation from Option B.

I would start with Option B if corrections are rare, and Option A if they happen often or if invalidation turns out to be too slow.

## 4. Where the refusal report comes from

Lambda@Edge writes its logs to CloudWatch in the region closest to the viewer, so the deny lines would be spread over many regions and hard to count. Instead I would turn on CloudFront standard logs to one S3 bucket. Each refused request shows up there with status 403 and its URI. A scheduled query, for example with Athena, counts the 403s on /transcripts/ paths. For the faculty, the simplest way is to put the faculty in the path, like /transcripts/eng/2026/stu-00417.json. Otherwise the query has to look up each student id. I would check which fields the current CloudFront log format includes before designing the query.

## 5. Where an edge function is the wrong tool

Surviving an edge location that cannot reach the origin is not something an edge function should do. I would use a CloudFront origin group with the main bucket as the primary origin and a replicated bucket in a second region as the secondary, so CloudFront fails over when the primary returns errors or times out. I would also look at the stale-if-error Cache-Control directive so the edge can keep serving a cached copy while the origin is unreachable, and I would check that CloudFront supports it for this case first. Sending the correction notice and building the Dean's report are also wrong for the edge, because nobody is waiting on them. They belong in regional functions.

## What I would measure first

1. How often transcripts are corrected, and how long a CloudFront invalidation really takes. If corrections are rare and invalidations finish well under five minutes, I would go with Option B. If invalidations sometimes take longer than five minutes, I would switch to Option A.
2. The cache hit ratio and origin request count for /transcripts/. If most transcripts are only read once, the cache saves very little and I would not spend effort on long TTLs.
3. How long the token check takes. If it runs in about a millisecond and the tokens are HMAC signed, I would move it to a CloudFront Function to save cost.
