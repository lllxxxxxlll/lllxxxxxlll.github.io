---
title: "美区 Apple ID 注册、充值与 ChatGPT 订阅：一步一步完成"
date: "2026-10-15"
lastmod: "2026-11-20"
draft: false
categories: ["教程"]
tags: ["Apple ID", "App Store", "ChatGPT", "礼品卡"]
summary: "从准备邮箱、注册美区 Apple ID，到设置 App Store、兑换礼品卡和确认 ChatGPT 订阅，按实际操作顺序整理。"
---

这篇文章把我之前分散的注册与充值经历，整理成一条可以顺着操作的路线：**准备邮箱与网络 → 注册美区 Apple ID → 完成 App Store 设置 → 兑换美区礼品卡 → 在 ChatGPT App 内订阅 → 确认订阅结果。**

我使用的是 iPhone 和 Safari。Apple 现在将 Apple ID 称为 Apple Account，下面仍沿用大家习惯的“Apple ID”。截图来自之前的实际操作，界面名称可能随版本变化；旧截图中的失败状态会单独说明。

本文走 Apple 账户余额支付这条路线：完成商店设置和礼品卡充值后，最后在 ChatGPT 的升级页面选择通过 Apple 升级，再完成订阅。服务是否可用，还取决于实际所在地区及账户条件。

## 01 准备：邮箱、网络、手机号和地址

### 邮箱：优先 Gmail，Outlook 和 QQ 也可以

准备一个**没有用于注册 Apple ID、能正常接收验证邮件的邮箱**。我的建议是优先使用 Gmail；如果 Google 账号不好注册，用 Outlook 也可以，已有可用的 QQ 邮箱也可以尝试。没有必要只为了注册 Apple ID，先卡在 Google 账号注册这一步。

这里选择的是 Apple ID 的登录邮箱。邮箱服务商、邮箱资料里的地区，与接下来表单中的 Apple 账户国家或地区是不同设置。

### 网络：先连接美国节点，再打开注册页面

按我这次操作的经验，先开启 VPN／代理，连接美国节点，并确认浏览器流量已经经过该节点。注册和首次设置期间保持网络稳定，避免来回切换节点。遇到创建失败时，网络是优先检查项；连接美国节点不代表每次都一定能通过注册。

### 手机号：先用自己长期持有的 +86 号码

我曾用 +86 手机号完成验证，所以可以先尝试自己的国内号码。选择 **China mainland (+86)** 后，在号码栏填写自己的 11 位手机号，不重复输入 +86。

能否接受该号码，以当次页面与验证结果为准。如果暂时收不到验证码，先核对号码、网络和重试频率，不要直接认定必须换成美国号码。号码也可能用于后续登录及找回账户，应使用自己可以长期接收验证码的号码。

### 地址：提前准备，填表时保持一致

到 App Store 账单资料步骤时，需要填写美国地址。原记录使用的是免税州 Delaware（特拉华州）的地址格式。下面保留原文的字段示例，方便对照表单；实际填写应使用你有权使用且适用于账户的资料，最终税额以结账页为准。

| 字段 | 原记录中的格式示例 |
| --- | --- |
| Street | 100 N Market St |
| City | Wilmington |
| State | Delaware（DE） |
| ZIP Code | 19801 |
| Country/Region | United States |

先准备好 Street（街道）、City（城市）、State（州）和 ZIP Code（邮编）。州、城市和邮编要彼此对应。App Store 账单资料与购买礼品卡时银行卡的账单资料属于两个不同场景，后者应与发卡行记录一致。

**完成标志：**邮箱可以收信、网络已准备好、手机号能收验证码，账单资料也已备齐。

## 02 注册美区 Apple ID

1. 用 Safari 打开 [account.apple.com](https://account.apple.com/)，进入创建 Apple 账户的页面。
2. 填写姓名和真实出生日期，**国家或地区选择 United States**。
3. 填写准备好的邮箱，按页面要求设置密码。
4. 电话国家码选择 **China mainland (+86)**，输入自己的手机号。
5. 完成页面要求的验证码、邮箱验证和手机验证。
6. 注册成功后保存登录信息，再继续设置 App Store。

<figure class="article-shot"><a href="/images/posts/us-apple-id-guide/s05-form-cn-phone.png" target="_blank" rel="noopener"><img src="/images/posts/us-apple-id-guide/s05-form-cn-phone.png" width="1179" height="2556" loading="lazy" decoding="async" alt="网页注册表单中的邮箱、密码和 +86 电话国家码"></a><figcaption>图 01 · 注册表单的邮箱、密码和电话区域。原图来自此前的一次重试，用于对照字段位置，不是注册成功凭证。电话国家码可以选择 +86，邮箱与手机号填写自己的资料。</figcaption></figure>

账号国家或地区选 United States，电话国家码选 +86，这两项可以分别填写，不要把它们当作同一个地区设置。

如果提示 **Your account cannot be created at this time**，先检查美国节点是否生效、邮箱是否已被使用，以及资料是否填写完整；不要短时间反复提交。还可以稍后重试，或换一个浏览器／官方创建入口。这个提示本身无法确定具体失败原因。

**完成标志：**可以使用新账号登录 Apple 账户页面。

## 03 登录 App Store，完成账单资料和电话验证

### 在 App Store 中换成新账号

打开 iPhone 的 **App Store → 右上角头像**，退出原来的商店账号，再登录刚注册的美区 Apple ID。本教程只需要切换商店账号，iCloud 可继续使用原来的账号。

首次使用时，如果出现“此 Apple ID 尚未在 iTunes Store 使用过”或类似提示，点击 **检查／Review**，按提示完成条款确认和账户资料。

### 确认地区，填写账单地址

确认商店国家或地区为 **United States**。如果页面提供 **None／无**，可以选择它，再填写姓名及对应的美国账单地址。本路线通过礼品卡向余额充值，不需要先尝试把国内万事达卡绑定到美区商店。

<figure class="article-shot"><a href="/images/posts/us-apple-id-guide/s14-add-payment-no-phone.png" target="_blank" rel="noopener"><img src="/images/posts/us-apple-id-guide/s14-add-payment-no-phone.png" width="1179" height="2556" loading="lazy" decoding="async" alt="Add Payment 页面中的 Billing Name 和 Billing Address"></a><figcaption>图 02 · Add Payment 页面。上半部分是姓名，下半部分是街道、城市、州和邮编，底部 Country/Region 显示 United States。本图没有展示 None 选项，具体以当前页面为准。</figcaption></figure>

如果这一步没有电话字段，按页面提示继续；不必为了找电话栏来回返回。后续可能会单独出现 Phone Number 页面。

<figure class="article-shot"><a href="/images/posts/us-apple-id-guide/s16-phone-number-page.png" target="_blank" rel="noopener"><img src="/images/posts/us-apple-id-guide/s16-phone-number-page.png" width="1179" height="2556" loading="lazy" decoding="async" alt="Phone Number 页面中选择 China mainland (+86) 及短信验证"></a><figcaption>图 03 · 独立的电话验证页面。选择对应国家码后填入自己的号码，再按提示选择短信或电话验证。</figcaption></figure>

如果仍然看到中国区资料，先确认 VPN 节点和当前登录的商店账号，再查看账户中保存的国家或地区。**开启 VPN 不会自动改掉已经保存的账户地区。**若账户确实仍是中国大陆，按 Apple 的国家或地区设置流程处理后再继续；需要切换地区时，应先处理余额、订阅和待完成交易。[地区设置说明](https://support.apple.com/en-us/118283)

如果没有 None，不要假定换成英文界面就会出现。检查地区、未结清交易和页面要求；需要补充有效付款方式时，以 Apple 的实际提示为准。

**完成标志：**App Store 已登录新账号，商店地区正确，首次账户检查已完成，可以正常下载免费应用。

## 04 购买美区礼品卡，兑换到 Apple 账户余额

### 购买与账户地区一致的礼品卡

商店设置完成后，准备**美区 Apple Gift Card**。购买前检查地区、金额和用途，充值金额应覆盖准备订阅的方案总额及可能的税费，具体金额以实际结账页为准。

可从 [Apple 美国官网礼品卡页面](https://www.apple.com/shop/buy-giftcard/giftcard)查看电子礼品卡的购买选项。填写收件邮箱并按商店要求付款，兑换码会通过相应渠道交付。

原记录尝试过国内发行的万事达卡。这类卡能否完成礼品卡订单，取决于 Apple 商店、发卡行、卡片权限和当次交易结果，不能保证每张卡都通过。用银行卡购买时，账单资料应与该卡在银行登记的资料一致；不要直接套用前面 App Store 的地址。

### 在 App Store 中兑换

1. 打开 **App Store → 右上角头像**，进入 Apple Account 页面，确认登录的是要充值的美区 Apple ID。
2. 找到页面下方的一排按钮，点击 **Add Money** 和 **Send Gift Card** 中间的 **Redeem Code（兑换代码）**。
3. 对电子兑换码选择**手动输入代码**，填入收到的兑换码。
4. 确认兑换，返回账户页检查余额是否增加。

<figure class="article-shot"><a href="/images/posts/us-apple-id-guide/s20-redeem-code-entry.jpg" target="_blank" rel="noopener"><img src="/images/posts/us-apple-id-guide/s20-redeem-code-entry.jpg" width="1179" height="2556" loading="lazy" decoding="async" alt="App Store 的 Apple Account 页面下方，Redeem Code 按钮位于 Add Money 和 Send Gift Card 之间"></a><figcaption>图 11 · 兑换入口在账户页下方三个按钮的正中间。点 Redeem Code 进入兑换页面。</figcaption></figure>

充值到这里，钱进入的是 **Apple 账户余额**，还没有完成 ChatGPT 订阅。Apple 官方说明，该余额可用于 App Store 内购及部分订阅；某些购买仍可能要求账户保留有效银行卡。[余额用途说明](https://support.apple.com/en-us/118245) · [礼品卡兑换步骤](https://support.apple.com/en-us/118242)

**完成标志：**目标美区 Apple ID 的账户页显示足够余额。

## 05 在 ChatGPT 中通过 Apple 升级，完成订阅

### 下载官方 App，登录要订阅的账号

在 App Store 中找到开发者为 **OpenAI** 的 ChatGPT 官方 App，下载后登录你真正要开通订阅的 ChatGPT 账号。

Apple ID 负责商店付款，ChatGPT 账号负责使用订阅。两者不是同一个账号；付款前尤其要确认 ChatGPT 登录的账号正确。

### 点击升级，留意“通过 Apple 升级”的小链接

进入 App 内的升级页面，例如对话页的升级按钮，或 **菜单 → 个人资料／设置 → 升级方案**。

在「获取 ChatGPT Plus」页面选中 **Plus**，然后看页面底部。图 12 中，**「通过 Apple 升级」就在黑色「升级仅需 $20」按钮下方，是一行带下划线的小字。** 点这行小字，会弹出 Apple 的「App 内购买」确认页。

<figure class="article-shot"><a href="/images/posts/us-apple-id-guide/s19-upgrade-through-apple.jpg" target="_blank" rel="noopener"><img src="/images/posts/us-apple-id-guide/s19-upgrade-through-apple.jpg" width="1206" height="2622" loading="lazy" decoding="async" alt="ChatGPT Plus 升级页底部，黑色升级按钮下方是带下划线的通过 Apple 升级链接"></a><figcaption>图 12 · 点黑色按钮下方带下划线的「通过 Apple 升级」，进入 Apple 内购。</figcaption></figure>

### 确认购买，并检查订阅是否生效

1. 点击通过 Apple 升级的入口后，按页面提示选择或核对目标订阅方案。
2. 在 Apple 的系统确认页核对计划、周期及总价，确认后完成要求的身份验证与购买。
3. Apple 会按适用的计费顺序使用可用余额；不一定会单独出现“选择账户余额”的按钮。如果要求补充付款方式，按实际提示处理。

<figure class="article-shot"><a href="/images/posts/us-apple-id-guide/s17-apple-in-app-confirmation-redacted.png" target="_blank" rel="noopener"><img src="/images/posts/us-apple-id-guide/s17-apple-in-app-confirmation-redacted.png" width="851" height="1849" loading="lazy" decoding="async" alt="ChatGPT Plus 的 App 内购买确认弹窗，显示月费及侧边按钮提示，账号邮箱已遮挡"></a><figcaption>图 13 · Apple 的“App 内购买”确认页。截图当时显示 US$19.99/月，并提示按两下侧边按钮确认。实际价格以结账页为准。账户邮箱已遮挡。</figcaption></figure>

付款完成后，回到 ChatGPT 设置检查方案是否升级，再打开 **iPhone 设置 → Apple 账户 → 订阅**。看到 ChatGPT Plus 列在 **Active（有效）** 下，就可以在这里查看续订日期。

<figure class="article-shot"><a href="/images/posts/us-apple-id-guide/s18-chatgpt-plus-active.jpg" target="_blank" rel="noopener"><img src="/images/posts/us-apple-id-guide/s18-chatgpt-plus-active.jpg" width="1179" height="2556" loading="lazy" decoding="async" alt="Apple 的 Subscriptions 页面在 Active 下列出 ChatGPT Plus 和续订日期"></a><figcaption>图 14 · Apple 订阅列表显示 ChatGPT Plus 已生效，条目下方显示续订日期。</figcaption></figure>

如果页面没有出现通过 Apple 升级的入口，或点击后仍进入银行卡／Apple Pay／Link 网页结账，不要把网页 Apple Pay 当成 Apple 账户余额付款。先核对当前 App 的实际购买选项；页面文案与可用选项可能变化。[iOS 升级说明](https://help.openai.com/en/articles/7905739-chatgpt-ios-app-upgrading-to-a-paid-subscription)

如果已经扣款但 ChatGPT 没显示升级，先核对付款时使用的 ChatGPT 账号，查看 Apple 订单记录，并尝试 App 中的“恢复购买”（如提供）；不要马上重复购买。

这是订阅服务，之后会按确认页显示的周期续费。不打算继续使用时，可以在 Apple 的订阅管理中取消后续续订。

**完成标志：**Apple 订阅记录与目标 ChatGPT 账号的付费方案都能确认。到这里，注册、充值和订阅这条路线才算完成。

## 附录：遇到这些页面，再回来排查

### A. 创建账户失败

先检查网络节点是否真正生效，再核对邮箱和资料，必要时隔一段时间重试。单凭报错不能确定是 IP、姓名还是号码导致，不需要把所有字段一次性重填。

<figure class="article-shot"><a href="/images/posts/us-apple-id-guide/s01-account-not-created.png" target="_blank" rel="noopener"><img src="/images/posts/us-apple-id-guide/s01-account-not-created.png" width="1179" height="2556" loading="lazy" decoding="async" alt="Your account cannot be created at this time 提示"></a><figcaption>图 05 · 原记录中的创建失败页面。它只证明当次未通过，不能单凭这张图判断失败原因。</figcaption></figure>

### B. 页面仍显示中国大陆，或者只有中国区付款选项

先确认 VPN 和当前登录账号，再检查保存的国家或地区；若地区不对，完成实际地区设置。页面使用中文并不直接等于中国区账号，应看 Country/Region 字段及账户资料。

<div class="article-shot-row">
<figure class="article-shot article-shot-wide"><a href="/images/posts/us-apple-id-guide/s07-profile-china-region.png" target="_blank" rel="noopener"><img src="/images/posts/us-apple-id-guide/s07-profile-china-region.png" width="1854" height="888" loading="lazy" decoding="async" alt="Apple 账户的国家或地区显示为中国大陆"></a><figcaption>图 06 · 这里实际保存的国家或地区是中国大陆，需要检查账户设置。</figcaption></figure>
<figure class="article-shot article-shot-medium"><a href="/images/posts/us-apple-id-guide/s06-payment-cn-ui.png" target="_blank" rel="noopener"><img src="/images/posts/us-apple-id-guide/s06-payment-cn-ui.png" width="1006" height="1081" loading="lazy" decoding="async" alt="包含银联和抖音支付的付款设置页面"></a><figcaption>图 07 · 原记录中的付款选项。结合商店地区和当前账号一起核对，不能只凭界面语言判断。</figcaption></figure>
</div>

### C. 电话提示必须为 7 位数字

看到 **The phone number must be a 7-digit number** 时，先确认自己填的是哪个电话栏：注册验证号码、受信任号码和账单联系电话可能使用不同格式。+86 验证页面先尝试纯数字填写；如果仍失败，检查国家码及表单要求，或转到 Apple 账户网页核对。不要随意截掉手机号来凑 7 位数字。

<figure class="article-shot"><a href="/images/posts/us-apple-id-guide/s15-phone-7digit-error.png" target="_blank" rel="noopener"><img src="/images/posts/us-apple-id-guide/s15-phone-7digit-error.png" width="1179" height="2556" loading="lazy" decoding="async" alt="The phone number must be a 7-digit number 报错"></a><figcaption>图 08 · 原记录中的号码格式报错。它不能证明所有美区账号必须使用美国号码，也不能仅凭截图确定内部解析原因。</figcaption></figure>

### D. 国内万事达卡添加失败

本路线已经选择礼品卡余额支付，因此无需把“绑定国内银行卡到美区 App Store”作为必经步骤。购买礼品卡时使用银行卡，与把该卡保存为商店付款方式是两件事。

<figure class="article-shot"><a href="/images/posts/us-apple-id-guide/s10-add-payment-error.png" target="_blank" rel="noopener"><img src="/images/posts/us-apple-id-guide/s10-add-payment-error.png" width="1179" height="2556" loading="lazy" decoding="async" alt="添加付款方式时提示 There was an error"></a><figcaption>图 09 · 原记录中的绑卡失败提示。本教程主线无需重复这一步；该提示本身不足以断定是哪种校验失败。</figcaption></figure>

### E. App Store 提示账户被禁用

如果提示账户在 App Store 和 iTunes 中被禁用，先按 Apple 的账户支持流程处理。更新应用要求原下载账号，与账户被禁用是不同问题；不要仅凭“其他应用还能下载”就断定原因，也不要保证删除重装就能恢复。

<figure class="article-shot"><a href="/images/posts/us-apple-id-guide/s09-appstore-account-disabled.png" target="_blank" rel="noopener"><img src="/images/posts/us-apple-id-guide/s09-appstore-account-disabled.png" width="1179" height="2556" loading="lazy" decoding="async" alt="账户已在 App Store 和 iTunes 中被禁用的提示"></a><figcaption>图 10 · 账户被禁用提示，遇到时优先联系 Apple 支持核实状态。</figcaption></figure>

### F. 点升级后进入网页 Apple Pay 结账

这是原记录走过的另一条结账路径，保留在这里供排查对照。要使用 Apple 账户余额，应回到 ChatGPT 的升级页面，查看是否提供通过 Apple 升级的入口。

<figure class="article-shot"><a href="/images/posts/us-apple-id-guide/s11-stripe-applepay-checkout.png" target="_blank" rel="noopener"><img src="/images/posts/us-apple-id-guide/s11-stripe-applepay-checkout.png" width="1179" height="2556" loading="lazy" decoding="async" alt="OpenAI 网页结账页面和 Apple Pay 银行卡确认弹层"></a><figcaption>图 04（排查对照） · 原记录中的网页结账与 Apple Pay 弹层。它显示的是银行卡支付，不是通过 App Store 使用账户余额的操作示例。沿用旧图号，方便对应之前的修改意见。</figcaption></figure>

## 参考资料

- [Apple：创建新的 Apple 账户](https://support.apple.com/en-us/108647)
- [Apple：更改账户国家或地区](https://support.apple.com/en-us/118283)
- [Apple：兑换礼品卡](https://support.apple.com/en-us/118242)
- [Apple：账户余额可以购买什么](https://support.apple.com/en-us/118245)
- [OpenAI：通过 iOS App 升级付费订阅](https://help.openai.com/en/articles/7905739-chatgpt-ios-app-upgrading-to-a-paid-subscription)

流程整理：2026-11-20。截图沿用原操作记录；具体入口、价格和可用付款方式以操作时的页面为准。
