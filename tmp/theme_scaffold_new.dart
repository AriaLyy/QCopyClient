      scaffoldBackgroundColor:
          // 液态玻璃 B: desktop surfaces sit INSIDE the glass sheet — their
          // scaffolds must be transparent so the aurora + glass show
          // through. Mobile keeps the solid window colour (zero drift).
          desktop
              ? Colors.transparent
              : (isLight ? QCopyColors.bgWindowLight : QCopyColors.bgWindowDark),