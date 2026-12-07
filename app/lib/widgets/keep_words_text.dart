import 'package:flutter/material.dart';

/// 한글 줄바꿈: 낱말(띄어쓰기 사이)이 줄 끝에서 가운데가 끊기지 않게 하는 글자 칸.
///
/// Flutter 는 한글을 글자마다 끊을 수 있는 글로 봐서, 좁은 휴대폰(320~360px)이나 큰 글자에서
/// "어르 / 신", "보 / 호자"처럼 낱말 가운데서 줄이 바뀌어요.
/// 여기서는 낱말을 한 덩어리씩 놓고, 자리가 모자라면 낱말째 다음 줄로 넘겨요.
/// - 특수 글자를 끼워 넣지 않아서 어떤 휴대폰·글꼴에서도 그대로 보임
/// - 한 낱말이 한 줄보다 길면 그 낱말만 안에서 끊김 (잘리지 않음)
/// - 화면 읽기 프로그램에는 원래 문장 그대로 읽힘
/// - 줄바꿈(\n)은 그대로 지킴
class KeepWordsText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final TextAlign textAlign;

  const KeepWordsText(this.text, {super.key, this.style, this.textAlign = TextAlign.start});

  WrapAlignment get _wrap => switch (textAlign) {
        TextAlign.center => WrapAlignment.center,
        TextAlign.right || TextAlign.end => WrapAlignment.end,
        _ => WrapAlignment.start,
      };

  CrossAxisAlignment get _cross => switch (textAlign) {
        TextAlign.center => CrossAxisAlignment.center,
        TextAlign.right || TextAlign.end => CrossAxisAlignment.end,
        _ => CrossAxisAlignment.start,
      };

  @override
  Widget build(BuildContext context) {
    final lines = text.split('\n');
    Widget line(String l) {
      final words = l.split(' ').where((w) => w.isNotEmpty).toList();
      if (words.length <= 1) return Text(l, style: style, textAlign: textAlign);
      return Wrap(
        alignment: _wrap,
        children: [
          for (var i = 0; i < words.length; i++)
            Text(i == words.length - 1 ? words[i] : '${words[i]} ', style: style),
        ],
      );
    }

    return Semantics(
      label: text,
      child: ExcludeSemantics(
        child: lines.length == 1
            ? line(lines.first)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: _cross,
                children: [for (final l in lines) line(l)],
              ),
      ),
    );
  }
}
