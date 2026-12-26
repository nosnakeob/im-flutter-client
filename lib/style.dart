import 'package:material_ui/material_ui.dart';

const accent = Color(0xff096958);
const ink = Color(0xff142f2e);
const muted = Color(0xff56716d);
const paper = Color(0xfff5f8f7);
const edge = Color(0xffdce6e3);

class Brand extends StatelessWidget {
  const Brand({super.key, this.light = false});
  final bool light;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: light ? const Color(0xffaff2d0) : accent,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(
          Icons.forum_rounded,
          color: light ? ink : Colors.white,
          size: 22,
        ),
      ),
      const SizedBox(width: 12),
      Text(
        'IM',
        style: TextStyle(
          color: light ? Colors.white : ink,
          fontSize: 24,
          letterSpacing: 1,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}
