#include "core/scene/scene_collision.h"
#include "core/scene/scene_movement.h"
#include <cmath>
#include <cstring>
#include <fstream>
#include <iostream>
#include <limits>
#include <source_location>
#include <sstream>
#include <stdexcept>
#include <utility>
using namespace pal4::portable;
void Check(bool value,const std::source_location where=std::source_location::current()){if(!value)throw std::runtime_error("scene collision failed at line "+std::to_string(where.line()));}
std::vector<CollisionTriangle> Wall(float z){return {{{Point3{-100,-100,z},Point3{100,-100,z},Point3{-100,100,z}}},{{Point3{100,-100,z},Point3{100,100,z},Point3{-100,100,z}}}};}
bool Near(Point3 a,Point3 b){for(unsigned i=0;i<3;++i)if(std::abs(a[i]-b[i])>1e-4f)return false;return true;}
int main(int argc,char** argv){try{
    if(argc==3){
        std::ifstream input(argv[1],std::ios::binary);const auto mesh=ReadCollision(input);SceneCollision collision;
        // 真实缓存按原atomic分组注册，保留每组顺序。
        for(std::size_t first=0;first<mesh.wall.size();){auto end=first+1;while(end<mesh.wall.size() && mesh.wall[end].atomic==mesh.wall[first].atomic)++end;
            collision.Add(CollisionGroup::wall,std::span(mesh.wall).subspan(first,end-first));first=end;}
        auto upper=std::array<float,4>{-158,30,40,5},lower=std::array<float,4>{-158,15,40,3};Point3 delta{.5f,0,.5f};collision.Resolve(upper,lower,delta);
        std::ofstream output(argv[2]);collision.WriteReport(output);return 0;
    }
    Check(argc==1);
    const auto geometry=Wall(0);auto upper=std::array<float,4>{0,2,-2,1},lower=std::array<float,4>{0,0,-2,1};
    SceneCollision empty;Point3 delta{1,0,1.5};empty.Resolve(upper,lower,delta);Check(Near(delta,{1,0,1.5}));
    SceneCollision wall;wall.Add(CollisionGroup::wall,geometry);delta={1,0,1.5};wall.Resolve(upper,lower,delta);
    Check(Near(delta,{1,0,1})); // 法向修正，切向仍可移动。
    delta={1,0,3};wall.Resolve(upper,lower,delta);Check(Near(delta,{0,0,0})); // 中心线穿墙硬阻挡。
    delta={0,0,-1};wall.Resolve(upper,lower,delta);Check(Near(delta,{0,0,-1}));
    // Compare the same contacts with and without the index, including exact
    // tangencies, partial groups, and the seam between two 64-face groups.
    const auto same=[](const auto& a,const auto& b){
        return std::memcmp(a.data(),b.data(),a.size()*sizeof(float))==0;
    };
    for(unsigned size:{31u,32u,34u,56u,57u,64u,65u,130u,257u}){
        for(unsigned offset:{0u,7u,8u,32u,63u,64u,127u,128u,size-2}){
            if(offset+1>=size)continue;
            std::vector<CollisionTriangle> large(size,Wall(500).front());
            large[offset]=geometry[0];large[offset+1]=geometry[1];
            SceneCollision blocked;blocked.Add(CollisionGroup::wall,large);
            for(float dz:{-1.f,std::nextafter(1.f,0.f),1.f,std::nextafter(1.f,2.f),1.5f,2.f,3.f}){
                Point3 expected{1,0,dz},actual=expected;
                auto a=upper,b=lower,c=upper,d=lower;
                wall.Resolve(a,b,expected);blocked.Resolve(c,d,actual);
                Check(same(a,c) && same(b,d) && same(expected,actual));
            }
        }
    }
    // Equidistant walls on different axes may produce different slide normals.
    // Preserve the original winner in both input orders.
    for(bool reversed:{false,true}){
        auto cross=geometry;
        for(auto& triangle:cross)for(auto& point:triangle.points)std::swap(point[0],point[2]);
        auto contacts=reversed?cross:geometry;
        const auto& other=reversed?geometry:cross;
        contacts.insert(contacts.end(),other.begin(),other.end());
        std::vector<CollisionTriangle> large(194,Wall(500).front());
        large[63]=contacts[0];large[64]=contacts[1];large[192]=contacts[2];large[193]=contacts[3];
        SceneCollision reference,indexed;
        reference.Add(CollisionGroup::wall,contacts);indexed.Add(CollisionGroup::wall,large);
        auto a=upper,b=lower;a[0]=b[0]=-2.f;
        auto c=a,d=b;
        Point3 expected{1.5f,0,1.5f},actual=expected;
        reference.Resolve(a,b,expected);indexed.Resolve(c,d,actual);
        Check(same(a,c) && same(b,d) && same(expected,actual));
    }
    {
        std::vector<CollisionTriangle> malformed(130,Wall(500).front());
        malformed.back().points[0][0]=std::numeric_limits<float>::quiet_NaN();
        bool rejected=false;
        try{wall.Add(CollisionGroup::wall,malformed);}catch(const std::invalid_argument&){rejected=true;}
        Check(rejected);
    }
    SceneCollision intri;intri.Add(CollisionGroup::intri,geometry);delta={0,0,4};intri.Resolve(upper,lower,delta);Check(Near(delta,{0,0,0}));
    {
        SceneMovement movement({});
        delta={0,0,4};movement.ResolvePlayerCollision(wall,upper,lower,delta,0);Check(Near(delta,{0,0,0}));
        movement.SuppressWallStage(true);
        delta={0,0,4};movement.ResolvePlayerCollision(wall,upper,lower,delta,0);Check(Near(delta,{0,0,4}));
        delta={0,0,4};movement.ResolvePlayerCollision(intri,upper,lower,delta,0);Check(Near(delta,{0,0,0}));
        movement.SuppressWallStage(false);
        delta={0,0,4};movement.ResolvePlayerCollision(wall,upper,lower,delta,0,false);Check(Near(delta,{0,0,4}));
        delta={0,0,4};movement.ResolvePlayerCollision(wall,upper,lower,delta,0);Check(Near(delta,{0,0,0}));
    }
    CollisionObjectProperties properties;properties.mode=0;properties.owner=77;properties.plugin=true;properties.callback=123;
    std::vector<std::pair<bool,unsigned>> events;
    SceneCollision objects([&](unsigned callback,bool enter,unsigned previous){Check(callback==123);events.emplace_back(enter,previous);});
    const auto object=objects.Add(CollisionGroup::object,geometry,properties);
    delta={0,0,1.5};objects.Resolve(upper,lower,delta);Check(events==std::vector<std::pair<bool,unsigned>>{{true,0}} && Near(delta,{0,0,1.5}));
    objects.Resolve(upper,lower,delta);Check(events.back()==std::pair<bool,unsigned>{true,1});
    delta={0,0,-1};objects.Resolve(upper,lower,delta);Check(events.back()==std::pair<bool,unsigned>{false,1});
    const auto count=events.size();delta={0,0,1.5};objects.Resolve(upper,lower,delta,77);Check(events.size()==count);
    bool enabled=true;SceneCollision observed([&](unsigned,bool,unsigned){throw std::logic_error("live event touched by snapshot");});
    observed.Add(CollisionGroup::object,geometry,properties,[&]{return enabled;});
    auto isolated=observed.SnapshotForDiagnostic();enabled=false;
    delta={0,0,1.5};isolated->Resolve(upper,lower,delta);
    std::ostringstream observed_report;observed.WriteReport(observed_report);
    Check(observed_report.str().find("\"resolves\":0")!=std::string::npos);
    objects.Replace(object,Wall(50));objects.Resolve(upper,lower,delta);Check(events.size()==count);
    objects.Remove(object);std::ostringstream report;objects.WriteReport(report);Check(report.str().find("\"objects\":0")!=std::string::npos);
    SceneCollision* removing_owner=nullptr;unsigned removing_handle{},removed{};
    SceneCollision removing([&](unsigned,bool,unsigned){removing_owner->Remove(removing_handle);++removed;});removing_owner=&removing;
    removing_handle=removing.Add(CollisionGroup::object,geometry,properties);delta={0,0,1.5};removing.Resolve(upper,lower,delta);Check(removed==1);
    removing.Resolve(upper,lower,delta);Check(removed==1);
    CollisionObjectProperties disabled=properties;disabled.plugin=false;SceneCollision filtered;
    filtered.Add(CollisionGroup::object,geometry,disabled);delta={0,0,1.5};filtered.Resolve(upper,lower,delta);
    disabled=properties;disabled.patch=true;disabled.hierarchy=false;filtered.Add(CollisionGroup::object,geometry,disabled);
    filtered.Resolve(upper,lower,delta); // 未提供事件服务，但不满足原筛选条件的形状不会调用它。
    SceneCollision hard;auto solid=properties;solid.mode=1;solid.hard_block=true;hard.Add(CollisionGroup::object,geometry,solid);
    delta={0,0,3};hard.Resolve(upper,lower,delta);Check(Near(delta,{0,0,0}));
    delta={0,0,1.5};
    SceneCollision no_events;no_events.Add(CollisionGroup::object,geometry,properties);bool rejected=false;
    try{no_events.Resolve(upper,lower,delta);}catch(const std::logic_error&){rejected=true;}Check(rejected);
    // 失败清理查询状态，后续使用不相交位移仍能正常查询。
    delta={0,0,-1};no_events.Resolve(upper,lower,delta);
    lower[3]=-1;rejected=false;try{wall.Resolve(upper,lower,delta);}catch(const std::logic_error&){rejected=true;}Check(rejected);
    std::cout<<"original collision groups, sphere response, slide, owner exclusion and event removal passed\n";
}catch(const std::exception& error){std::cerr<<error.what()<<'\n';return 1;}}
