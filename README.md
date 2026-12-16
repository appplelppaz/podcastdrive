# Listening

ポッドキャストを、1文ずつ「原文 → 日本語訳 → 語彙 → 解説 → 原文」の順に聞いて学ぶための道具です。
運転中・ランニング中に、画面をほとんど見ずに使うことを想定しています。

```
app/      Listening          iPhone・iPad で聞くアプリ（PWA）
studio/   Listening Studio   Mac で教材を作るアプリ
docs/     デザインの計画
```

## 流れ

1. **Mac**: `studio/Listening Studio.command` をダブルクリックする。この Mac にある音声と字幕を自動で探して、言語ごとに並べる。
   - デスクトップの `Podcasts` フォルダ（中のフォルダもすべて）
   - Apple Podcasts のアプリでダウンロードした音声と、自動で作られた字幕
2. **Mac**: 訳・解説がまだない回にチェックを入れて **Prompt** を押す。
   - Apple Podcasts の回は、Podcasts フォルダの `言語/番組名` にコピーされる（フォルダ分け）。
   - Claude に頼むための文（ファイルの場所と手順）ができるので **Copy** して、Mac の Claude Code に貼る。
   - Claude が、字幕があれば字幕から、なければ音声から字幕を作ってから、教材の `.json` を音声の隣に作る。
3. **Mac**: Studio に戻ると、その回が **Notes ready** になる。チェックを入れて **Make** を押すと、
   訳・解説の音声（Mac の中の AI 音声 Kokoro）を作り、音声の隣に `名前.listening.json` と `名前.listening.m4a` ができる。
4. **iPhone・iPad**: その2つのファイルを Google ドライブなど iPhone から見える場所に置き、Listening の **Add** で選ぶ。

## Listening Studio（Mac）

初めてのときは、右クリック →「開く」で開いてください（インターネットから取ったファイルのため）。
最初の起動のとき、音声合成（Kokoro）・文字起こし（Whisper）・辞書をこの Mac に入れます（数分、数 GB）。

- Studio の作業中のファイル（文字起こし・声の途中のもの）は、NAS がつながっていれば `Claude/Listening/Studio/work` に置きます。
- **Studio は Claude を呼びません。** 訳・語彙・解説は、Prompt の文を Claude に渡して作ってもらいます（Studio の中で待たされず、利用量も自分で調整できます）。
  決まりは `studio/guide.md`、作った後の確かめは `studio/validate.py`（形・時刻・訳のずれ）と `studio/review.py`（説明が足りない難しい語・易しすぎる説明・訳に混ざった原語）。どちらも Prompt の文に書いてあります。
- **Level**（B1・B2・C1、既定 B2）は Prompt の文に入り、どこからを「難しい」とするかが変わります。

| Level | 説明する語 | 向いている人 |
| --- | --- | --- |
| B1 | やや珍しい語から説明する。説明がいちばん多い | 日常の話題なら分かるが、ニュースの語彙はまだ足りない |
| B2 | ニュースや専門の話題でつまずく語だけ | 普通の話題は大体分かる |
| C1 | かなり珍しい語・専門用語だけ。説明がいちばん少ない | ほとんど分かり、難しい語だけ確かめたい |

- **Voice**: 訳・解説を読む日本語の声。**Test** で聞ける。原語の語句は、その言語の声で読みます。
  - Kokoro の声（jf_alpha など5種類）
  - この Mac の声（名前の後ろに「(Mac)」。Kyoko・Otoya など、iPhone と同じ声。「拡張」や「プレミアム」は
    システム設定 → アクセシビリティ → 読み上げコンテンツ → システムの声 から入れる）
  - どれを選んでも、声は音声ファイルに入るので、iPhone で途中から別の声に変わることはありません。
- **Made**: 音声を作り終えた回は Made になり、一覧の下にまとまって選べなくなります（記録は Mac に残る）。作り直すときだけ **Again**、Finder で見るときは **Show**。
- 単語ごとの時刻がない字幕（以前の Whisper で作ったもの）は、Make のときに音声から字幕を作り直します（読んでいる単語を強調するため。訳・解説の `.json` はそのまま）。
- **言語の見分け方**（確かなものから順に）: 言語のフォルダ名 → 字幕の `xml:lang` → `.json` の `sourceLanguage` → Apple Podcasts の番組の言語 → 題名の文字と語。
- Apple Podcasts を読むには、「システム設定 → プライバシーとセキュリティ → フルディスクアクセス」で「ターミナル」をオンにします。
- Settings の **Podcasts** はライブラリの場所、**Other files** は置き場所が決まらない回のファイルの置き場所です。

## Listening（iOS アプリ。`ios/`）

iPhone・iPad で使うアプリです。Web アプリと同じ使い方で、次の点がよくなっています。

- 画面をロックしても、最後まで流れ続ける（運転中・ランニング中）。
- 車・ロック画面・イヤホンの「前へ・次へ」で文を移る。電話が来たら止まり、その位置から続けられる。
- 端末の声で読む教材も、選んだ声のまま読む（iOS の読み上げを直接使う）。
- 取り込んだ教材はアプリの中に保存する（消えない・通信なしで聞ける）。
- iPad は左に一覧、右に文の一覧。再生は全画面で大きな字幕。

取り込むもの: Studio で作った `名前.listening.json` と `名前.listening.m4a`（訳・解説の声入り）。
以前の形（`.mp3`・`.json`・`.ttml`）もそのまま取り込めます（変換は Web アプリと同じコードで行う）。

### iPhone・iPad に入れる

1. Mac で `ios/Listening.command` をダブルクリックする（初回は右クリック →「開く」）。
   - NAS の `Claude` フォルダ（`/Volumes/<NAS>/Claude`）を自動で見つけ、その中のこのプロジェクトのフォルダ
     `Claude/Listening/iOS` にソースを写して、そこで組み立てる（Mac の空きを使わない）。
     見つからないときだけ Finder の画面で `Claude` フォルダを選ぶ。
   - XcodeGen を入れ、Xcode でアプリを組み立てて `Claude/Listening/iOS/Listening.ipa` を作り、Sideloadly を開きます。
2. iPhone をケーブルでつなぎ、Sideloadly に `Listening.ipa` を入れて、Apple ID で **Start**。iPad も同じようにする。
3. 初めてのときは、iPhone の「設定 → 一般 → VPNとデバイス管理」で自分の Apple ID を信頼し、
   「設定 → プライバシーとセキュリティ → デベロッパモード」をオンにする（iOS が求めたとき）。

- 無料の Apple ID で入れたアプリは、7日ごとに入れ直しが必要です（Sideloadly で同じ操作）。
  年額の Apple Developer Program に入ると1年使えます。
- GitHub の **Actions → iOS** でも、変更のたびに同じ `.ipa` が作られます（Artifacts の Listening-ipa）。

## Listening（Web アプリ）

- iPhone: https://podcastdrive-app.vercel.app
- iPad: https://podcastdrive-app.vercel.app/ipad/

Safari で開き、共有メニューの「ホーム画面に追加」を選びます。取り込んだ教材は端末の中に保存され、通信なしで聞けます。

| 操作 | ジェスチャー | 車・ロック画面・イヤホン |
| --- | --- | --- |
| 一時停止 / 再開（止めた所から） | タップ | 再生 / 一時停止 |
| 次へ（原文 → 訳 → 語彙 → 解説 → 次の文） | 左にスワイプ | 次の文 |
| 1つ戻る | 右にスワイプ | 前の文 |
| 今の文を最初から | 長押し | — |

Studio で作った教材は、訳・解説も音声ファイルに入っているので、画面をロックしたままでも続けて流れます。

以前の形（`.mp3`・`.json`・`.ttml` を一緒に選ぶ）もそのまま取り込めます。その場合、訳と解説は端末の声で読み上げます。

## 確認

```bash
python3 -m unittest discover -s studio/tests
```

```bash
bash app/tests/run_e2e.sh
```

必要なもの: python3、ffmpeg、espeak-ng、node、Playwright（Chromium）。テストは外部のサービスを使いません。
