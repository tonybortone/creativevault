# Phosphor icons

Phosphor Icons (https://phosphoricons.com), regular weight, MIT licence (LICENSE here, the same file as apps/mac/ThirdParty/phosphor/LICENSE).

Only the icons the extension draws are kept. Each file holds the path data of the icon on Phosphor's 256 by 256 grid, copied from the Mac app's vendored set (apps/mac/Sources/CreativeVaultCore/Icons/AppIcons.swift, written by apps/mac/scripts/make-app-icons.py from phosphor-icons/core), so the extension and the app draw the same shapes. Nothing is fetched at build time. The fill is currentColor, so the tokens decide the colour in light and dark mode.
