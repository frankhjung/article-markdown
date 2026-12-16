---
title: "Test Markdown"
author: "[Frank Jung](https://www.linkedin.com/in/frankjung/)"
date: 16 December 2026
tags: [test,markdown]
---

![© Frank H Jung 2026](images/banner.jpg)

## Introduction

This is a test plain [markdown](https://www.markdownguide.org/) article.

>
> Note: Add your own content ...
>

## Code

```bash
# this is what code will look like
ARRAY=(hop skip jump)
IFS=$'\n' sorted=($(sort <<<"${ARRAY[*]}"))
for i in "${sorted[@]}";do echo "$i"; done
```

## Table

This is what a table will look like:

| header | header | header |
| ------ | ------ | ------ |
| cell   | cell   | cell   |
| cell   | cell   | cell   |

## Mathematics

In markdown, mathematics gets rendered as:

$${\mathbf{v}_1,\mathbf{v}_2,\ldots,\mathbf{v}_n}$$

Or inline as $e^{i \pi} + 1 = 0$.
