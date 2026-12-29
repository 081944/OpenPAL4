#pragma once
#include "ui/game/control_page_view.h"
namespace Rml {class Context;}
namespace pal4::rmlui {
enum class RootSizing { converted,source_maximum };
std::shared_ptr<portable::ControlPageView> CreateControlPageView(Rml::Context&,std::string root,portable::UiReader,std::string layout,std::function<void()> activated={},RootSizing sizing=RootSizing::converted);
// On a temporary control lock, an eligible movement HUD can hide its
// document until SetPresented(true). Passing false always releases it.
void HideMovementHudControl(portable::ControlPageView&,bool temporary);
// Override a screen-docked document's authored vertical anchor without
// changing the source-coordinate SetPosition contract.
void SetControlPageRootTopDocked(portable::ControlPageView&,bool top);
// Flip only the authored background, never its child buttons or hit regions.
void SetControlPageSpriteFlippedY(portable::ControlPageView&,std::string_view control,bool flipped);
#ifdef PAL4_OHOS
// Optional diagnostic trace for dynamic bar sizing on HarmonyOS.
void SetControlPageTracePath(std::string path);
#endif
}
