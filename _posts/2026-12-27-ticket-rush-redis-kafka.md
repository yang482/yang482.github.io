---
title: "Redis, Kafka 무작정 해보기"
date: 2026-12-27 23:43:00 +0900
project: ticket-rush
categories: [Ticket Rush, 대용량 트래픽 처리]
tags: [redis, kafka, postgresql, k6]
comments: true
---

실무에서 Redis는 캐시로만 써 봤고 Kafka는 써 본 적이 없었다.

요청이 몰릴 때 Redis와 Kafka를 적용하면 처리량과 응답 시간이 얼마나 달라질까?

한정된 수량의 티켓을 선착순으로 예매하는 상황을 가정했다.  
처음에는 성능만 비교해 보려고 DB에서 별다른 동시성 제어 없이 재고를 차감했다.

그런데 준비한 티켓보다 더 많이 팔리는 방식과 정확히 수량을 맞춰 파는 방식의 처리량을 비교해도 될까?

결국 조건부 `UPDATE`로 초과 판매를 막은 뒤, 이를 기준으로 Redis와 Kafka를 차례로 적용해 봤다.

PS. 이왕 한 김에 NO-LOCK과 조건부 `UPDATE`의 결과도 함께 공유한다.

> **측정 환경 및 기준**
>
> 모든 실험은 MacBook Pro 한 대에서 서버, DB, k6를 함께 실행하여 진행했다.  
> 별도 언급이 없는 경우 3회 측정한 중앙값을 사용했으며,  
> 회차별 편차를 고려해 10% 이내의 차이는 유의미한 성능 차이로 보지 않았다.
>
> 절대적인 수치보다는 동일한 환경에서의 개선 전후 차이에 중점을 두어야 한다.
{: .prompt-info }

## 성능을 비교하기 전에

티켓 1,000장에 초당 최대 8,000건의 예매 요청을 보냈다.

| 재고 차감 방식 | 준비 수량 | 판매 수량 | 초과 판매 |
| :--- | ---: | ---: | ---: |
| NO-LOCK | 1,000장 | 5,367장 | 4,367장 |
| 조건부 UPDATE | 1,000장 | 1,000장 | 0장 |

마지막 한 장을 두 사람이 동시에 조회하면 둘 다 예매에 성공할 수 있다.

그래서 재고가 남아 있을 때만 차감하는 조건부 `UPDATE`로 바꿨다.

DB가 같은 행에 락을 걸어 한 번에 한 요청씩 처리한다.

예매는 성공했는데 응답을 받지 못해 같은 요청을 다시 보내는 경우도 있다.  
재시도할 때는 같은 `requestId`를 보내고, DB에 유니크 제약을 걸어 예매가 한 번만 저장되도록 했다.  
이렇게 요청의 멱등성을 보장하는 처리는 NO-LOCK 때부터 적용했다.

## Redis와 Kafka를 붙여 보니

재고 차감을 Redis의 `DECR`로 옮겼다. 그런데 p95 응답 시간은 여전히 2초가 넘었다.

요청 내역을 살펴보니 158,293건 중 예매에 성공한 건 1,000건뿐이었다.
나머지 **157,293건(99.4%)은 매진**이었다.

재고 차감은 Redis로 옮겼지만,  
매진 응답을 보낼 때마다 여전히 DB에서 중복 요청인지, 해당 공연 ID가 존재하는지 확인하고 있었다.  
대부분의 요청이 여전히 DB를 거치다 보니 응답 시간에 큰 차이가 없었던 것으로 보인다.

그래서 이 두 가지 확인과 재고 차감을 Redis에서 Lua 스크립트 하나로 처리했다.

매진 요청은 Redis에서 처리가 끝났지만, 재고를 확보한 요청은 여전히 DB에 예매 내역을 저장할 때까지 기다려야 했다.

그래서 Kafka를 적용했다.  
Redis에서 재고를 확보한 뒤 예매 정보를 Kafka로 보내고,  
브로커가 메시지를 받았다는 확인이 오면 API가 응답하도록 했다.  
DB에 예매 내역을 저장하는 일은 별도의 컨슈머가 맡았다.

이제 API는 DB 저장이 끝날 때까지 기다리지 않는다.  
그래서 성공 응답의 의미도 예매 완료(`201 Created`)에서 예매 접수(`202 Accepted`)로 바뀌었다.

![재고 1,000장에 최대 초당 8,000건을 요청했을 때 DB, Redis, Kafka 방식별 p95 응답 시간과 초과 판매 건수](/assets/img/ticket-rush/redis-kafka/01-stages.svg)

차이가 가장 컸던 건 **매진 요청이 DB를 거치지 않게 된 시점**이었다.  
처리량은 초당 3,884건에서 7,000건으로 늘었고, p95는 2,158ms에서 1.13ms로 줄었다.

Kafka까지 붙였을 때는 p95가 1.36ms였다. 전체 요청 중 실제로 저장할 예매는 1%도 안 됐다.

그럼 DB에 저장해야 하는 예매 건수가 많아지면 어떨까?

## 응답은 빨라졌는데 저장은 언제 끝날까?

부하 조건은 그대로 두고 티켓을 1,000장에서 10만 장으로 늘렸다.

Redis Lua로 재고를 확보한 뒤 DB에 저장하고 응답했을 때 p95는 7,212ms였다.  
Kafka로 저장을 비동기 처리하니 6.59ms까지 줄었다.

그런데 k6는 이미 테스트를 끝냈는데 컨슈머는 여전히 예매 내역을 저장하고 있었다.  
10만 건을 모두 저장하기까지 **65초가 더 걸렸다.**

그럼 컨슈머를 늘리면 그만큼 빨라질까?

생각해 보면 컨슈머가 몇 개든 예매 한 건을 저장할 때마다 같은 공연의 재고를 한 장씩 차감한다.  
결국 같은 행을 UPDATE하려면 앞선 트랜잭션이 끝날 때까지 기다려야 한다.  
충분히 예상할 수 있는 병목 지점이다.

그래서 이번에는 예매 10만 건을 미리 쌓아 두고 세 가지 조건에서 저장 속도만 비교해 봤다.

- 컨슈머 1개로 한 건씩 저장
- 컨슈머 3개로 한 건씩 저장
- 컨슈머 1개로 여러 건을 모아 배치 저장

![컨슈머 수와 배치 크기에 따른 초당 저장 건수. 한 건씩 저장할 때는 3회 중앙값, 배치는 크기별 1회 측정](/assets/img/ticket-rush/redis-kafka/04-consumer-speed.svg)

컨슈머를 3배로 늘렸는데 초당 저장 건수는 1,244건에서 1,469건으로 약 18% 늘었다.

반면 컨슈머 하나로 500건씩 모아 저장하니 초당 76,988건을 처리했다.  
같은 공연의 예매 500건을 저장할 때 재고도 한 번에 500장 차감하면 되니, 재고를 UPDATE하는 횟수가 그만큼 줄었다.

2,000건씩 모았을 때가 가장 빨랐지만 한 번에 처리하는 양이 많아지면 실패했을 때 되돌려야 할 양도 많아진다.  
일단 500건으로 정하고 다시 티켓 10만 장을 팔아 봤다.

![티켓 10만 장에 최대 초당 8,000건을 요청했을 때 응답 시간, 판매량, 테스트 종료 후 저장 대기 시간 비교](/assets/img/ticket-rush/redis-kafka/03-stock100k.svg)

p95는 6.59ms에서 6.61ms로 거의 차이가 없었다.  
대신 k6가 끝난 뒤 DB 저장이 끝날 때까지 기다린 시간은 **65초에서 0초**로 줄었다.

## 정리

처음엔 Redis와 Kafka를 붙이면 얼마나 빨라질지가 궁금했다.

막상 해보니 티켓이 1,000장일 때는 매진된 뒤에도 계속 DB를 조회하는 게 문제였고,  
10만 장일 때는 같은 공연의 재고를 한 장씩 차감하는 게 문제였다.

결국 대용량 트래픽을 처리하고 데이터 정합성을 보장하기 위해서는 Redis와 Kafka 같은 인프라도 중요하지만,  
이를 활용하는 애플리케이션의 설계 역시 중요했다.

어떤 시점에 DB에 접근할지, 어떻게 데이터를 저장할지,  
중복 요청에 대한 멱등성은 어떻게 보장할지 등 고민해야 할 것들이 많았다.

Redis와 Kafka를 마법 같은 도구라고 생각했다.  
하지만 직접 써 보니 알아서 마법을 부려 주지는 않았다.  
마법은 결국 사람이 부려야 한다.

이 프로젝트 하나로 모든 경험을 대신할 수는 없겠지만,  
Redis와 Kafka를 언제, 왜 사용해야 하는지 조금이나마 이해할 수 있었다.

## 그래프별 측정 원본

각 실험의 회차별 폴더에서  
`summary.json`으로 k6 측정값을, `verify.txt`로 초과 판매와 재고 불일치 여부를 확인할 수 있다.  
Kafka 실험의 저장 대기 시간과 컨슈머 단독 실험의 초당 저장 건수는 `drain.txt`에 있다.

- **티켓 1,000장** — [NO-LOCK](https://github.com/yang482/ticket-rush/tree/debfd59af00e95d51df15aab4f4425bd968643b3/load-test/results/redis-kafka/05-no-lock) · [조건부 UPDATE](https://github.com/yang482/ticket-rush/tree/debfd59af00e95d51df15aab4f4425bd968643b3/load-test/results/redis-kafka/07-conditional-update) · [Redis DECR](https://github.com/yang482/ticket-rush/tree/debfd59af00e95d51df15aab4f4425bd968643b3/load-test/results/redis-kafka/08-redis) · [Redis Lua](https://github.com/yang482/ticket-rush/tree/debfd59af00e95d51df15aab4f4425bd968643b3/load-test/results/redis-kafka/09-redis-lua) · [Kafka](https://github.com/yang482/ticket-rush/tree/debfd59af00e95d51df15aab4f4425bd968643b3/load-test/results/redis-kafka/11-kafka)
- **컨슈머 저장 속도** — [컨슈머 1개](https://github.com/yang482/ticket-rush/tree/debfd59af00e95d51df15aab4f4425bd968643b3/load-test/results/redis-kafka/14-kafka-backlog-baseline) · [컨슈머 3개](https://github.com/yang482/ticket-rush/tree/debfd59af00e95d51df15aab4f4425bd968643b3/load-test/results/redis-kafka/15-kafka-consumers3) · [배치 10건](https://github.com/yang482/ticket-rush/tree/debfd59af00e95d51df15aab4f4425bd968643b3/load-test/results/redis-kafka/16-kafka-batch10) · [배치 100건](https://github.com/yang482/ticket-rush/tree/debfd59af00e95d51df15aab4f4425bd968643b3/load-test/results/redis-kafka/16-kafka-batch100) · [배치 500건](https://github.com/yang482/ticket-rush/tree/debfd59af00e95d51df15aab4f4425bd968643b3/load-test/results/redis-kafka/16-kafka-batch500) · [배치 2000건](https://github.com/yang482/ticket-rush/tree/debfd59af00e95d51df15aab4f4425bd968643b3/load-test/results/redis-kafka/16-kafka-batch2000)
- **티켓 10만 장** — [Redis Lua](https://github.com/yang482/ticket-rush/tree/debfd59af00e95d51df15aab4f4425bd968643b3/load-test/results/redis-kafka/12-redis-lua-stock100k) · [Kafka](https://github.com/yang482/ticket-rush/tree/debfd59af00e95d51df15aab4f4425bd968643b3/load-test/results/redis-kafka/13-kafka-stock100k) · [Kafka + 배치 500건](https://github.com/yang482/ticket-rush/tree/debfd59af00e95d51df15aab4f4425bd968643b3/load-test/results/redis-kafka/17-kafka-batch500-live)
