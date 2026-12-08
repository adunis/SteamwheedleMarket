local _, ns = ...
local W, S = ns.Widgets, ns.SalesTiming
local T = { generation=0 }
ns.SalesTimingWindow = T

local function Build()
    local f=W.Window("SteamwheedleSalesTiming",940,690,"Sales timing - Europe/Rome")
    T.frame=f; tinsert(UISpecialFrames,"SteamwheedleSalesTiming")
    if UIParent and UIParent.GetWidth and UIParent.GetHeight then
        f:SetScale(math.min(1,(UIParent:GetWidth()-30)/940,(UIParent:GetHeight()-60)/690))
    end
    f:SetScript("OnHide",function() T.generation=T.generation+1 end)
    local function Label(text,x,y)
        local l=W.FS(f); l:SetPoint("TOPLEFT",x,y); l:SetText(text); return l
    end
    local function Edit(label,x,y,width,value)
        Label(label,x,y)
        local e=W.EditBox(f,width,"",nil,nil,"InputBoxTemplate")
        e:SetPoint("TOPLEFT",x,y-18); e:SetText(value or ""); return e
    end
    T.from=Edit("From date (inclusive)",14,-36,125,"")
    T.to=Edit("To date (inclusive)",155,-36,125,"")
    T.start=Edit("From hour",300,-36,70,"18")
    T.finish=Edit("To hour (24 = midnight)",390,-36,130,"24")
    T.minimum=Edit("Minimum units/hour",542,-36,110,"1")
    T.search=Edit("Item name / ID",674,-36,245,"")
    T.house=ns.db.settings.marketHouse or (UnitFactionGroup and UnitFactionGroup("player")) or "Horde"
    T.houseButton=W.Button(f,140,T.house,function(btn)
        local items={}
        for _,v in ipairs(ns.HOUSES) do local h=v; items[#items+1]={text=h,func=function() T.house=h;btn:SetText(h);T.Draw() end} end
        W.PopupMenu(btn,items)
    end)
    T.houseButton:SetPoint("TOPLEFT",14,-83)
    T.dayButton=W.Button(f,150,"All weekdays",function(btn)
        local items={{text="All weekdays",func=function() T.weekday=nil;btn:SetText("All weekdays");T.Draw() end}}
        for i,v in ipairs(S.days) do local day=i;items[#items+1]={text=v,func=function() T.weekday=day;btn:SetText(S.days[day]);T.Draw() end} end
        W.PopupMenu(btn,items)
    end)
    T.dayButton:SetPoint("LEFT",T.houseButton,"RIGHT",10,0)
    local apply=W.Button(f,100,"Apply filters",function() T.requestedItem=nil; T.Draw() end)
    apply:SetPoint("LEFT",T.dayButton,"RIGHT",10,0)
    Label("Dates: YYYY-MM-DD; blank = all retained dates (28 days). Overnight hour ranges work.",14,-112)
    T.note=Label("",14,-132);T.note:SetWidth(910);T.note:SetWordWrap(true);T.note:SetHeight(38);T.note:SetJustifyV("TOP")
    T.list=W.ListView(f,{
        {key="name",title="Item",flex=true,justify="LEFT",sort=function(r)return ns.ItemName(r.id) end},
        {key="rate",title="Selected hours: units/h",width=155,sort=function(r)return r.rate end},
        {key="hours",title="Watched hours",width=120,sort=function(r)return r.hours end},
    },{
        sortState={key="rate",desc=true},
        isSelected=function(r)return T.selected==r.id end,
        onClick=function(r)T.selected=r.id;T.list:DrawRows();T.DrawGrid()end,
        emptyText=function()return "No matches with enough dated observations. Try wider dates or a lower minimum."end,
        fill=function(row,r)row.cols.name:SetText(ns.ItemName(r.id));row.cols.rate:SetText(r.rate and string.format("%.2f",r.rate) or "Learning");row.cols.hours:SetText(string.format("%.1f",r.hours))end,
    })
    T.list:SetPoint("TOPLEFT",14,-176);T.list:SetPoint("TOPRIGHT",-14,-176);T.list:SetHeight(180)
    T.title=Label("Select an item for its whole-week heatmap",14,-365)
    T.peak=Label("",14,-385);T.peak:SetWidth(910)
    local x,y=60,-425
    for h=0,23 do Label(string.format("%02d",h),x+h*35,y+19) end
    T.cells={}
    for d=1,7 do
        Label(S.days[d],14,y-(d-1)*25-4)
        for h=0,23 do
            local index=(d-1)*24+h+1
            local b=CreateFrame("Button",nil,f);b:SetSize(32,22);b:SetPoint("TOPLEFT",x+h*35,y-(d-1)*25)
            b.bg=b:CreateTexture(nil,"BACKGROUND");b.bg:SetAllPoints();b.bg:SetColorTexture(.13,.15,.16,1)
            b.text=W.FS(b,"GameFontHighlightSmall","CENTER");b.text:SetAllPoints();b.text:SetText("?")
            b:SetScript("OnEnter",function()
                local c=T.measure and T.measure.cells[index]
                GameTooltip:SetOwner(b,"ANCHOR_TOP");GameTooltip:AddLine(string.format("%s %02d:00-%02d:00 Europe/Rome",S.days[d],h,(h+1)%24))
                GameTooltip:AddLine(c and string.format("%.2f estimated units/h; %.2f units / %.2f watched hours; %d dates",c.rate,c.units,c.hours,c.dateCount) or "Not observed (not zero sales)",1,1,1,true)
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave",GameTooltip_Hide);T.cells[index]=b
        end
    end
    Label("? = unobserved; dot = observed zero; brighter = faster sales. Grid uses the date limits, all weekdays/hours.",14,-610)
    local footer=Label("Inferred market sales, not your sale probability. Likely reposts are excluded heuristically; own activity is not yet removed by ID.\nCompanion updates load on /reload. Rome daylight-saving time is applied to each dated observation.",14,-632)
    footer:SetWidth(910);footer:SetWordWrap(true);footer:SetHeight(42)
end

function T.DrawGrid()
    T.measure=T.selected and S.Measure(T.timing.items[T.selected],T.slots,T.hourStart,T.hourEnd,T.weekday) or nil
    T.title:SetText(T.selected and ns.ItemName(T.selected).." - whole week, selected dates" or "Select an item for its whole-week heatmap")
    T.peak:SetText(T.measure and S.Peak(T.measure.best) or "")
    local highest=0
    for _,c in pairs(T.measure and T.measure.cells or {}) do highest=math.max(highest,c.rate) end
    for i,b in ipairs(T.cells) do
        local c=T.measure and T.measure.cells[i]
        local level=c and highest>0 and math.sqrt(c.rate/highest) or 0
        b.bg:SetColorTexture(c and .12+.65*level or .13,c and .22+.58*level or .15,c and .2+.18*level or .16,1)
        b.text:SetText(not c and "?" or c.rate==0 and "." or string.format(c.rate>=10 and "%.0f" or "%.1f",c.rate))
    end
end

function T.Draw()
    if not T.frame then return end
    T.generation=T.generation+1;local generation=T.generation
    local from,err=S.Date(T.from:GetText());local to,err2=S.Date(T.to:GetText())
    local a,b,minimum=tonumber(T.start:GetText()),tonumber(T.finish:GetText()),tonumber(T.minimum:GetText())
    T.selected=T.requestedItem;T.measure=nil;T.list:SetItems({})
    T.timing={items={}};T.slots={};T.hourStart=0;T.hourEnd=24;T.DrawGrid()
    if err or err2 or (from and to and from>to) then T.note:SetText(err or err2 or "From date must be on or before To date.");return end
    if not a or not b or a%1~=0 or b%1~=0 or a<0 or a>23 or b<0 or b>24 or a==b or not minimum or minimum<0 then
        T.note:SetText("Use whole hours 0-23 for From, 0-24 for To, different endpoints, and a nonnegative minimum.");return
    end
    T.hourStart=a;T.hourEnd=b
    local house=ns.BlizzData.HouseFor(ns.MarketKey(T.house))
    local timing=house and house.timing
    if not timing or timing.v~=1 or timing.zone~="Europe/Rome" or not next(timing.items or {}) then
        T.note:SetText("No dated history loaded for this house. Let the updated companion compare snapshots, then /reload. Older hourly totals cannot supply dates.");return
    end
    T.timing=timing;T.slots=S.Prepare(timing,from,to)
    local ids={};for id in pairs(timing.items) do ids[#ids+1]=id end;table.sort(ids)
    local query=(T.search:GetText() or ""):lower();local rows={};local index=1
    local function Step()
        if generation~=T.generation or not T.frame:IsShown() then return end
        local last=math.min(index+39,#ids)
        for j=index,last do
            local id=ids[j]
            if query=="" or (tonumber(query) and id==tonumber(query)) or (not tonumber(query) and ns.ItemName(id):lower():find(query,1,true)) then
                local m=S.Measure(timing.items[id],T.slots,a,b,T.weekday)
                if (m.rate and m.rate>=minimum) or id==T.requestedItem then rows[#rows+1]={id=id,rate=m.rate,hours=m.hours} end
            end
        end
        index=last+1
        T.note:SetText(string.format("Reading dated history: %d / %d items...",last,#ids))
        if index<=#ids then C_Timer.After(0,Step);return end
        T.list:SetItems(rows)
        local best;for _,r in ipairs(rows) do if not best or (r.rate or -1)>(best.rate or -1) then best=r end end
        T.selected=T.requestedItem or (best and best.id);T.DrawGrid()
        T.note:SetText(string.format("%d matches. Each chosen hour needs 30+ observed minutes; ranked by average hourly rate. %s",#rows,
            time()-(timing.latest or 0)>21600 and "History is stale (over 6h); update companion and /reload." or "History current as of the loaded companion snapshot."))
        if T.requestedItem then T.note:SetText(timing.items[T.requestedItem]
            and "Item view: all retained dates. Unobserved cells are blank; rates need more history. Apply filters to rank matches."
            or "No dated observations for this item yet. Update companion data, then /reload.") end
    end
    Step()
end

function T.Show(itemID, house)
    if not T.frame then Build() end
    T.requestedItem=tonumber(itemID)
    if T.requestedItem then
        T.search:SetText(tostring(T.requestedItem))
        T.from:SetText("");T.to:SetText("");T.start:SetText("0");T.finish:SetText("24");T.minimum:SetText("0")
        T.weekday=nil;T.dayButton:SetText("All weekdays")
        if house=="Alliance" or house=="Horde" or house=="Neutral" then T.house=house;T.houseButton:SetText(house) end
    end
    T.frame:Show();T.Draw()
end
SLASH_STEAMWHEEDLETIMING1="/swmtime"
SlashCmdList.STEAMWHEEDLETIMING=function()T.Show()end
