        child: collapsed
                ? _navBody(context, scheme, content)
                : Tooltip(message: label, child: _navBody(context, scheme, content)))
            : _navBody(context, scheme, content),
