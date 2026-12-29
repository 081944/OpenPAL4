#pragma once

#include "secondary_combat.h"
#include <RmlUi/Core.h>
#include <memory>
#include <stdexcept>

namespace pal4::sdl_game {
// Rendering any Rml document also submits its siblings. Keep the live result
// page and its level-up hints together, separate from the main scene UI.
class BattleEnding {
    static constexpr char name[]="pal4-secondary-ending";
    struct RemoveContext {
        void operator()(Rml::Context*) const { Rml::RemoveContext(name); }
    };
    Rml::Context& primary_;
    std::unique_ptr<Rml::Context,RemoveContext> context_;
public:
    explicit BattleEnding(Rml::Context& primary)
        :primary_(primary), context_(Rml::CreateContext(name,primary.GetDimensions())){
        if(!context_)throw std::runtime_error("cannot create secondary ending context");
    }

    Rml::Context& Context(){
        const auto viewport=SecondaryBattleViewport();
        const auto size=viewport.width?Rml::Vector2i{viewport.width,viewport.PageHeight()}:primary_.GetDimensions();
        if(context_->GetDimensions()!=size)context_->SetDimensions(size);
        return *context_;
    }
};
}
