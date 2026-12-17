#!/usr/bin/env python3
"""画面の確認用の教材（架空の英文と中国語の文、無音の音声）を OUT_DIR に書く。CI のスクリーンショットで使う。"""
import json
import os
import struct
import sys

out = sys.argv[1]
os.makedirs(out, exist_ok=True)


def wav(path, seconds):
    n = int(8000 * seconds)
    with open(path, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", 36 + n * 2) + b"WAVEfmt " + struct.pack("<IHHIIHH", 16, 1, 1, 8000, 16000, 2, 16))
        f.write(b"data" + struct.pack("<I", n * 2) + bytes(n * 2))


def episode(name, lang, channel, sentences):
    segs, words_xml, t = [], [], 0.5
    for i, (orig, tr, words, grammar, say) in enumerate(sentences, 1):
        toks = orig.split() if lang != "zh" else list(orig)
        b = t
        spans = []
        for w in toks:
            spans.append('<span begin="%.3f" end="%.3f" podcasts:unit="word">%s</span>' % (t, t + 0.4, w))
            t += 0.4
        words_xml.append('<p begin="%.3f" end="%.3f"><span begin="%.3f" end="%.3f" podcasts:unit="sentence">%s</span></p>'
                         % (b, t, b, t, (" " if lang != "zh" else "").join(spans)))
        fmt = lambda x: "00:%02d:%06.3f" % divmod(x, 60)  # noqa: E731
        segs.append({"id": i, "begin": fmt(b), "end": fmt(t), "original": orig, "translation": tr, "words": words,
                     "grammar": grammar, "speak": {"vocab": [[w["word"], w["meaning"]] for w in words[:2]], "grammar": say}})
        t += 0.6
    meta = {"title": channel + " - " + name, "channel": channel, "episode": name, "publishDate": "2026-12-01",
            "sourceLanguage": lang, "targetLanguage": "ja"}
    stem = os.path.join(out, "[%s] %s (20261201)" % (channel, name))
    with open(stem + ".json", "w", encoding="utf-8") as f:
        json.dump({"metadata": meta, "segments": segs}, f, ensure_ascii=False)
    with open(stem + ".ttml", "w", encoding="utf-8") as f:
        f.write('<tt xmlns="http://www.w3.org/ns/ttml" xmlns:podcasts="http://podcasts.apple.com/transcript-ttml-internal" xml:lang="%s">'
                '<body dur="%.1f"><div>%s</div></body></tt>' % (lang, t + 1, "".join(words_xml)))
    wav(stem + ".wav", t + 1)


episode("Unacceptable conduct at work", "en", "Business Daily", [
    ("So what do we think counts as unacceptable conduct from a boss?", "では、上司のどんな振る舞いが許されないものだと言えるでしょうか？",
     [{"word": "counts as", "meaning": "とみなされる", "pos": "句動詞"}, {"word": "conduct", "meaning": "振る舞い", "pos": "名詞"}], "", []),
    ("I do think shouting at staff members and having people walk off the job is quite damning.",
     "スタッフに怒鳴ったり、人が仕事を投げ出したりしているのは、かなり致命的だと本当に思います。",
     [{"word": "damning", "meaning": "決定的に不利な", "pos": "形容詞"}, {"word": "walk off the job", "meaning": "仕事を放り出して去る", "pos": "句動詞"}],
     "長い主語は shouting と having people walk off の2つで、そのあとの is が述語です。",
     [["ja", "長い主語は"], ["en", "shouting"], ["ja", "と"], ["en", "having people walk off"], ["ja", "の2つで、そのあとの"], ["en", "is"], ["ja", "が述語です。"]]),
    ("And other microbes have a harder time of it.", "そして、ほかの微生物はもっと苦戦します。",
     [{"word": "have a harder time of it", "meaning": "より苦労する", "pos": "熟語"}], "", []),
    ("That's all for today.", "今日はここまでです。", [], "", []),
])
episode("在北京送外卖", "zh", "故事FM", [
    ("我在北京送了三年外卖。", "私は北京で3年間フードデリバリーをしていました。",
     [{"word": "外卖", "meaning": "フードデリバリー", "pos": "名詞", "reading": "wàimài"}], "", []),
    ("每天都要跑很多地方。", "毎日たくさんの場所を回らなければなりません。", [], "", []),
])
