<p align="center">
  <img src="assets/app-icon.png" width="128" alt="MP3 タイトル編集のアイコン">
</p>

<h1 align="center">MP3 タイトル編集 for macOS</h1>

<p align="center">
  ファイル名や音声を変えず、MP3内部のタイトル情報（ID3タグ）だけを書き換える小さなMacアプリです。
</p>

## 特徴

- MP3をドラッグ＆ドロップ、またはファイル選択で読み込み
- 現在のタイトルを自動表示
- `⌘C`、`⌘V`、`⌘A`、`⌘O`、`⌘S`に対応
- 音声を再圧縮せず、元のファイル名も維持
- 書き込み後にタイトルを読み返して検証
- 変更前コピーを同じフォルダへ残す安全設定（既定でオン）
- 完全ローカル動作。音声ファイルを外部サービスへ送信しません

## 動作環境

- macOS 13以降
- Xcode Command Line Tools（ビルド時）
- `ffmpeg` / `ffprobe`（実行時）

Homebrewを利用している場合、FFmpegは次のコマンドで導入できます。

```sh
brew install ffmpeg
```

アプリは `/opt/homebrew/bin`、`/usr/local/bin`、`/usr/bin` の順でFFmpegを探します。

## ビルド

```sh
make
```

生成物は次の場所に作成されます。

```text
build/MP3 タイトル編集.app
```

ビルドとスモークテストをまとめて実行する場合：

```sh
make verify
```

アイコンをSVGから再生成する場合は `librsvg` が必要です。

```sh
brew install librsvg
make icon
```

## 使い方

1. アプリを開く
2. MP3を画面へドロップするか、「ファイルを選ぶ」を押す
3. 新しいタイトルを入力またはペーストする
4. 必要に応じてバックアップ設定を確認する
5. 「タイトルを変更」を押す

タイトルの書き換えにはFFmpegのストリームコピーを使います。音声ストリームを再エンコードせず、既存のメタデータを引き継いだうえでタイトルだけを更新します。

## プロジェクト構成

```text
.
├── Info.plist
├── Makefile
├── assets/
│   └── app-icon.png
├── resources/
│   ├── AppIcon.icns
│   └── AppIcon.svg
├── scripts/
│   ├── make_icns.py
│   ├── regenerate-icon.sh
│   └── smoke-test.sh
└── src/
    └── main.m
```

## 配布について

ローカルビルドはad-hoc署名です。他のMacへ一般配布する場合は、Developer ID署名とAppleの公証を追加すると、利用者がより安全に開けます。

## ライセンス

現時点ではライセンスを指定していません。第三者による利用・改変・再配布を許可する公開リポジトリにする場合は、公開前にライセンスを選択してください。
