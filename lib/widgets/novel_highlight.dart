import 'package:flutter/material.dart';
import '../services/novel_search.dart';
import '../services/reading_marks.dart';

Text novelText(
  String text, {
  required TextStyle style,
  required TextAlign align,
  required ReadingSpot? highlight,
  required int block,
  int start = 0,
  bool indent = false,
  TextScaler? scaler,
}) {
  final prefix = indent ? '　　' : '';
  final range = highlightRange(highlight, block, start, text.length);
  if (range == null) {
    return Text(
      '$prefix$text',
      style: style,
      textAlign: align,
      textScaler: scaler,
    );
  }
  return Text.rich(
    TextSpan(
      children: [
        TextSpan(text: '$prefix${text.substring(0, range.from)}'),
        TextSpan(
          text: text.substring(range.from, range.to),
          style: const TextStyle(
            backgroundColor: Color(0xffffde80),
            color: Color(0xff302100),
          ),
        ),
        TextSpan(text: text.substring(range.to)),
      ],
    ),
    style: style,
    textAlign: align,
    textScaler: scaler,
  );
}
