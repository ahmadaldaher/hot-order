import 'package:flutter/material.dart';

class CenteredBody extends StatelessWidget {
  const CenteredBody({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: LayoutBuilder(
          builder: (_, box) => ListView(
            padding: EdgeInsets.symmetric(
              vertical: 24,
              horizontal: box.maxWidth > 600 ? (box.maxWidth - 560) / 2 : 16,
            ),
            children: children,
          ),
        ),
      );
}
