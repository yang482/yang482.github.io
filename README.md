# Y's Blog

[S.H.YANG의 개발 블로그](https://yang482.github.io/)입니다. Jekyll과 [Chirpy](https://github.com/cotes2020/jekyll-theme-chirpy) 7.6.0을 사용합니다.

## 로컬에서 실행하기

Ruby 3.3과 Bundler가 필요합니다. 저장소 루트에서 실행합니다.

```sh
bundle install
bundle exec jekyll serve --livereload
```

[로컬 블로그](http://localhost:4000)를 열어 확인합니다. `_config.yml`을 바꾸면 서버를 다시 시작합니다.

## 프로젝트와 저장소 추가하기

`_data/projects.yml`에 프로젝트를 추가합니다. 저장소가 하나면 기존처럼 `repo`에 주소를 적습니다. 여러 개면 아래 예시처럼 `repos`에 이름과 주소를 표시할 순서대로 적습니다.

```yaml
- id: my-platform
  name: My Platform
  preview: 서비스 배포 자동화
  summary: API와 웹 서비스를 각각 빌드하고 배포하는 과정을 기록합니다.
  stack: [Java, React, Kubernetes]
  repos:
    - name: Backend
      url: https://github.com/example/platform-api
    - name: Frontend
      url: https://github.com/example/platform-web
    - name: Infrastructure
      url: https://github.com/example/platform-infra
```

`repos`에 주소가 있는 항목이 있으면 `repo`보다 우선합니다. 공개할 저장소가 없으면 두 속성을 모두 생략할 수 있습니다. 실험 결과 링크는 `results`로 따로 지정합니다.

관련 글의 머리말에는 저장소 수와 관계없이 `project: my-platform`처럼 프로젝트의 `id`를 적습니다.

## 글 쓰기

`_posts/2026-12-25-example.md`처럼 날짜와 영문 슬러그로 파일 이름을 정합니다. 아래 예시에서 날짜와 내용을 바꿉니다.

```markdown
---
title: 요청과 응답으로 이해하는 HTTP
date: 2026-12-25 10:00:00 +0900
description: 브라우저가 서버에 요청을 보내고 응답을 받는 과정을 살펴봅니다.
categories: [시스템 디자인]
tags: [http]
comments: true
---

본문을 여기에 씁니다.
```

- 주소는 기본적으로 `/posts/example/`입니다. 발행 후 주소를 바꾸면 새 글 머리말에 `redirect_from: /posts/example/`으로 이전 주소를 남깁니다. Giscus는 경로로 토론을 찾으므로 기존 댓글도 확인합니다.
- 소개는 `_tabs/about.md`, 프로필과 댓글 설정은 `_config.yml`, 이미지는 `assets/img/`에서 관리합니다.
- 댓글은 [blog-comments](https://github.com/yang482/blog-comments/discussions)에 연결됩니다. 글마다 `comments: false`로 끌 수 있습니다.

## 테마 관리

테마 소스를 저장소에 포함합니다. 글만 쓸 때는 Node.js가 필요 없습니다. 테마 소스나 npm 의존성을 변경할 때는 Node.js 24에서 아래 명령을 실행하고 `assets/js/dist/`와 `_sass/vendors/`의 변경도 함께 커밋합니다.

```sh
npm ci
npm test
npm run build
```

Ruby 의존성은 `bundle update`, npm 의존성은 `npm update`로 갱신합니다. 두 잠금 파일을 함께 검토하고 Linux 배포용 플랫폼을 유지합니다.

## 배포 전 확인

```sh
JEKYLL_ENV=production bundle exec jekyll build
bundle exec htmlproofer _site --disable-external
```

`main`에 푸시하면 [GitHub Actions](https://github.com/yang482/yang482.github.io/actions/workflows/jekyll.yml)에서 빌드한 뒤 GitHub Pages에 배포합니다. 실패하면 먼저 build와 deploy 중 어느 단계에서 멈췄는지 확인합니다.
