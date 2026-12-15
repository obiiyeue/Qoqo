--[[
═══════════════════════════════════════════════════════════════════════════════
	ROBLOX GAMING OVERLAY — ULTIMATE PERFORMANCE UI
	Phiên bản : 1.0.0 (Studio-safe / LocalScript)
	Ngôn ngữ  : Luau (Roblox)

	CÁCH DÙNG
	1. Mở Roblox Studio → Explorer → StarterGui.
	2. Insert Object → LocalScript, đặt tên "GamingOverlay".
	3. Xóa nội dung mặc định, dán toàn bộ file này vào.
	4. Nhấn Play để kiểm tra.

	⚠️ BẮT BUỘC dùng LocalScript. Nếu dùng Script (server) thì
	   Players.LocalPlayer sẽ nil và overlay sẽ không chạy (có cảnh báo rõ).

	NGUYÊN TẮC TRUNG THỰC VỀ API (quan trọng)
	• FPS      : đo thật từ RunService.Heartbeat.
	• Ping     : đo thật bằng Player:GetNetworkPing().
	• Memory   : Stats:GetTotalMemoryUsageMb() nếu có, fallback gcinfo()
	             (= bộ nhớ Luau, KHÔNG phải tổng RAM thiết bị).
	• CPU %    : Roblox KHÔNG cung cấp cho LocalScript → hiển thị "N/A".
	• Nhiệt độ : Roblox KHÔNG có API nhiệt độ thiết bị → hiển thị "N/A".
	• Băng thông ↓/↑ : chỉ đọc từ Stats.Network nếu client expose,
	             không có thì hiển thị "N/A". TUYỆT ĐỐI không bịa số.
	• QualityLevel : LocalScript KHÔNG được phép đổi mức đồ họa toàn cục.
	             "Low Graphics" chỉ chỉnh những property Lighting/Terrain/
	             Particle mà Roblox cho phép script sửa, đồng thời hướng dẫn
	             người chơi đặt Graphics Quality = 1 trong Settings của Roblox.

	TỐI ƯU HIỆU SUẤT
	• Không Background phủ toàn màn hình, không BlurEffect, không Tween loop,
	  không ParticleEmitter trang trí, không Shadow cho UI.
	• Stats chỉ chạy khi bảng System Information / Network đang mở,
	  cập nhật tối đa 2 lần/giây và chỉ ghi Text khi giá trị thay đổi.
	• Mọi connection đều được Track() và Disconnect khi Destroy.
═══════════════════════════════════════════════════════════════════════════════
]]

--// ══════════════════════ 1. SERVICES ══════════════════════
local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")
local Stats             = game:GetService("Stats")
local Lighting          = game:GetService("Lighting")
local Workspace         = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
	warn("[GamingOverlay] Hãy chạy bằng LocalScript trong StarterGui (Players.LocalPlayer đang nil).")
	return
end
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

-- Nơi đặt GUI: executor có gethui() thì dùng, không thì PlayerGui (LocalScript trong Studio)
local GuiParent = PlayerGui
do
	local okHui, hui = pcall(function()
		return (typeof(gethui) == "function") and gethui() or nil
	end)
	if okHui and typeof(hui) == "Instance" then GuiParent = hui end
end

--// ══════════════════════ 2. CONFIG (tùy chỉnh tại đây) ══════════════════════
local CONFIG = {
	UpdateInterval   = 0.5,   -- giây giữa 2 lần cập nhật stats (0.5 = 2 lần/giây)
	FpsHistoryMax    = 24,    -- số cột của biểu đồ FPS mini
	MemoryBarScaleMb = 2048,  -- chỉ để vẽ thanh Memory tương đối, KHÔNG phải % RAM thật

	Colors = {
		Red        = Color3.fromRGB(255, 35, 45),
		RedDark    = Color3.fromRGB(140, 8, 14),
		RedSoft    = Color3.fromRGB(255, 70, 80),
		Carbon     = Color3.fromRGB(8, 8, 11),
		Panel      = Color3.fromRGB(14, 14, 18),
		Card       = Color3.fromRGB(18, 18, 24),
		CardLine   = Color3.fromRGB(90, 16, 22),
		White      = Color3.fromRGB(255, 255, 255),
		Gray       = Color3.fromRGB(165, 168, 178),
		GrayDark   = Color3.fromRGB(95, 98, 108),
		Green      = Color3.fromRGB(45, 230, 90),
		Yellow     = Color3.fromRGB(255, 190, 40),
		Orange     = Color3.fromRGB(255, 110, 35),
		Purple     = Color3.fromRGB(190, 70, 255),
		BlueSoft   = Color3.fromRGB(150, 175, 255),
		TrackOff   = Color3.fromRGB(52, 54, 62),
	},

	--[[
		SCRIPT MANAGER — danh sách KHAI BÁO HỢP LỆ của chính bạn.
		Roblox không cung cấp API liệt kê "script đang chạy" trong game,
		nên đây là registry hiển thị thông tin, không phải cơ chế dò/executor.
		Hãy sửa tên/trạng thái theo dự án thật của bạn trong Studio.
	]]
	ScriptRegistry = {
		{ Name = "Maru",       Status = "Running", Version = "1.0.0" },
		{ Name = "Banana Cat", Status = "Loaded",  Version = "1.0.0" },
	},
}

local C = CONFIG.Colors

--// ══════════════════════ 3. STATE + CONNECTION MANAGER ══════════════════════
local State = {
	FPSBoost  = false,
	FixLag    = false,
	LowGFX    = false,
	GameMode  = false,
	FPS       = 0,
	PingMs    = 0,
	Destroyed = false,
}

local Connections = {}
local function Track(conn)
	table.insert(Connections, conn)
	return conn
end

local function DisconnectAll()
	for _, conn in ipairs(Connections) do
		pcall(function() conn:Disconnect() end)
	end
	table.clear(Connections)
end

--// ══════════════════════ 4. UI HELPERS ══════════════════════
local function Create(className, props, parent)
	local inst = Instance.new(className)
	for key, value in pairs(props or {}) do
		if key ~= "Parent" then
			inst[key] = value
		end
	end
	if parent then inst.Parent = parent end
	return inst
end

local function AddCorner(parent, radius)
	return Create("UICorner", { CornerRadius = UDim.new(0, radius or 8) }, parent)
end

local function AddStroke(parent, color, thickness, transparency)
	return Create("UIStroke", {
		Color = color, Thickness = thickness or 1,
		Transparency = transparency or 0, ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

local function AddPadding(parent, left, right, top, bottom)
	return Create("UIPadding", {
		PaddingLeft = UDim.new(0, left or 0), PaddingRight = UDim.new(0, right or 0),
		PaddingTop = UDim.new(0, top or 0), PaddingBottom = UDim.new(0, bottom or 0),
	}, parent)
end

-- Ô vuông cơ bản để vẽ icon bằng Frame (không phụ thuộc emoji/font lạ)
local function Box(parent, pos, size, color, corner, rotation, transparency)
	local f = Create("Frame", {
		Position = pos, Size = size, BackgroundColor3 = color,
		BackgroundTransparency = transparency or 0, BorderSizePixel = 0,
		Rotation = rotation or 0, Active = false,
	}, parent)
	if corner and corner > 0 then AddCorner(f, corner) end
	return f
end

local function Label(parent, pos, size, text, fontSize, color, bold, alignX)
	return Create("TextLabel", {
		Position = pos, Size = size, BackgroundTransparency = 1, BorderSizePixel = 0,
		Text = text, Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham,
		TextSize = math.max(1, math.floor(fontSize + 0.5)), TextColor3 = color, TextXAlignment = alignX or Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center, Active = false,
	}, parent)
end

--// ══════════════════════ 5. ICON FACTORY (vẽ bằng Frame, siêu nhẹ) ══════════════════════
local Icon = {}

function Icon.Create(kind, parent, size, color)
	size = size or 30
	color = color or C.Red
	local holder = Create("Frame", {
		Size = UDim2.fromOffset(size, size), BackgroundTransparency = 1,
		BorderSizePixel = 0, Active = false, ClipsDescendants = false,
	}, parent)

	if kind == "EyeLogo" then
		-- Logo cánh/ mắt kiểu ROG cách điệu: 2 cánh chéo + chấm giữa
		Box(holder, UDim2.new(0, 1, 0.5, -6), UDim2.fromOffset(size * 0.52, 5), color, 2, -24)
		Box(holder, UDim2.new(1, -size * 0.52 - 1, 0.5, 1), UDim2.fromOffset(size * 0.52, 5), color, 2, 24)
		local dot = Box(holder, UDim2.new(0.5, -3, 0.5, -3), UDim2.fromOffset(6, 6), color, 3)
		dot.ZIndex = holder.ZIndex + 1

	elseif kind == "Rocket" then
		local body = Box(holder, UDim2.new(0.5, -5, 0.5, -9), UDim2.fromOffset(10, 18), color, 5, 45)
		Box(body, UDim2.new(0.5, -2, 0, 4), UDim2.fromOffset(4, 4), C.White, 2)
		Box(holder, UDim2.new(0.5, -10, 1, -7), UDim2.fromOffset(5, 6), color, 1, 20)
		Box(holder, UDim2.new(0.5, 5, 1, -7), UDim2.fromOffset(5, 6), color, 1, -20)

	elseif kind == "Bolt" then
		Box(holder, UDim2.new(0.5, -2, 0, 2), UDim2.fromOffset(5, 13), color, 1, 18)
		Box(holder, UDim2.new(0.5, -7, 0, 11), UDim2.fromOffset(11, 5), color, 1, -8)
		Box(holder, UDim2.new(0.5, -4, 0, 14), UDim2.fromOffset(5, 12), color, 1, 18)

	elseif kind == "Monitor" then
		local scr = Box(holder, UDim2.new(0, 2, 0, 3), UDim2.new(1, -4, 0, size - 12), Color3.new(0, 0, 0), 3, 0, 1)
		AddStroke(scr, color, 2, 0)
		Box(holder, UDim2.new(0.5, -1, 1, -8), UDim2.fromOffset(2, 5), color, 0)
		Box(holder, UDim2.new(0.5, -6, 1, -3), UDim2.fromOffset(12, 2), color, 1)

	elseif kind == "Wifi" then
		holder.ClipsDescendants = true
		for i, d in ipairs({ 12, 20, 28 }) do
			local ring = Box(holder, UDim2.new(0.5, -d / 2, 1, -d / 2 - 2), UDim2.fromOffset(d, d), color, d / 2, 0, 1)
			AddStroke(ring, color, 2, (i - 1) * 0.18)
		end
		Box(holder, UDim2.new(0.5, -2, 1, -5), UDim2.fromOffset(4, 4), color, 2)

	elseif kind == "Script" then
		local doc = Box(holder, UDim2.new(0, 5, 0, 2), UDim2.new(1, -10, 1, -4), Color3.new(0, 0, 0), 2, 0, 1)
		AddStroke(doc, color, 2, 0)
		for i = 0, 2 do
			Box(holder, UDim2.new(0, 9, 0, 8 + i * 6), UDim2.new(1, -18, 0, 2), color, 1)
		end

	elseif kind == "Chip" then
		local chip = Box(holder, UDim2.new(0, 6, 0, 6), UDim2.new(1, -12, 1, -12), Color3.new(0, 0, 0), 2, 0, 1)
		AddStroke(chip, color, 2, 0)
		Box(holder, UDim2.new(0.5, -3, 0.5, -3), UDim2.fromOffset(6, 6), color, 1)
		for _, x in ipairs({ 8, 14, 20 }) do
			Box(holder, UDim2.new(0, x, 0, 1), UDim2.fromOffset(2, 5), color, 0)
			Box(holder, UDim2.new(0, x, 1, -6), UDim2.fromOffset(2, 5), color, 0)
		end

	elseif kind == "Chart" then
		local heights = { 9, 15, 12, 20 }
		for i, h in ipairs(heights) do
			Box(holder, UDim2.new(0, 2 + (i - 1) * 7, 1, -h - 2), UDim2.fromOffset(5, h), i == 4 and color or C.White, 1)
		end

	elseif kind == "Gamepad" then
		local padBody = Box(holder, UDim2.new(0, 1, 0, 7), UDim2.new(1, -2, 0, size - 14), color, 7, 0, 0.12)
		AddStroke(padBody, color, 1, 0)
		Box(holder, UDim2.new(0, 7, 0.5, -1), UDim2.fromOffset(8, 2), C.White, 1)
		Box(holder, UDim2.new(0, 10, 0.5, -4), UDim2.fromOffset(2, 8), C.White, 1)
		Box(holder, UDim2.new(1, -9, 0.5, -4), UDim2.fromOffset(3, 3), C.White, 2)
		Box(holder, UDim2.new(1, -13, 0.5, 1), UDim2.fromOffset(3, 3), C.White, 2)

	elseif kind == "Gear" then
		local ring = Box(holder, UDim2.new(0, 4, 0, 4), UDim2.new(1, -8, 1, -8), color, size, 0, 1)
		AddStroke(ring, C.White, 2, 0)
		Box(holder, UDim2.new(0.5, -2, 0.5, -2), UDim2.fromOffset(4, 4), C.White, 2)
		for _, r in ipairs({ 0, 90, 45, -45 }) do
			Box(holder, UDim2.new(0.5, -1, 0, 0), UDim2.fromOffset(2, 5), C.White, 0, r)
		end

	elseif kind == "Temp" then
		Box(holder, UDim2.new(0.5, -2, 0, 2), UDim2.fromOffset(4, size - 10), color, 2)
		Box(holder, UDim2.new(0.5, -4, 1, -9), UDim2.fromOffset(8, 8), color, 4)

	elseif kind == "Ram" then
		local m = Box(holder, UDim2.new(0, 2, 0, 6), UDim2.new(1, -4, 1, -12), Color3.new(0, 0, 0), 2, 0, 1)
		AddStroke(m, color, 2, 0)
		for i = 0, 2 do Box(holder, UDim2.new(0, 6 + i * 7, 0, 10), UDim2.fromOffset(4, 7), color, 0) end

	elseif kind == "Check" then
		local bg = Box(holder, UDim2.fromOffset(0, 0), UDim2.fromOffset(size, size), C.Green, size)
		Label(bg, UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), "✓", size * 0.62, C.White, true, Enum.TextXAlignment.Center)
	end

	return holder
end

--// ══════════════════════ 6. DRAG (kéo thả) ══════════════════════
local Drag = {}

function Drag.Make(frame, handle)
	local dragging, dragStart, startPos = false, nil, nil

	Track(handle.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging, dragStart, startPos = true, input.Position, frame.Position
			local conn
			conn = Track(input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					dragging = false
					if conn then conn:Disconnect() end
				end
			end))
		end
	end))

	Track(UserInputService.InputChanged:Connect(function(input)
		if not dragging then return end
		if input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch then
			local cam = Workspace.CurrentCamera
			local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
			local delta = input.Position - dragStart
			local newX = startPos.X.Offset + delta.X
			local newY = startPos.Y.Offset + delta.Y
			-- Kẹp trong màn hình để không kéo UI ra ngoài tầm tay
			local sx, sy = startPos.X.Scale * vp.X, startPos.Y.Scale * vp.Y
			newX = math.clamp(newX, -sx - frame.AbsoluteSize.X + 40, vp.X - sx - 40)
			newY = math.clamp(newY, -sy, vp.Y - sy - 32)
			frame.Position = UDim2.new(startPos.X.Scale, newX, startPos.Y.Scale, newY)
		end
	end))
end

--// ══════════════════════ 7. EFFECTS ENGINE (hoàn tác được) ══════════════════════
--[[
	Effects không Destroy bất cứ thứ gì. Mọi thay đổi đều ghi lại giá trị gốc
	và khôi phục khi tắt toggle → an toàn cho gameplay, test được trong Studio.
]]
local Effects = { Active = {}, Originals = {}, Applied = {} }

function Effects.ApplyProp(group, inst, prop, value)
	if not inst then return end
	local ok, current = pcall(function() return inst[prop] end)
	if not ok then return end

	Effects.Originals[inst] = Effects.Originals[inst] or {}
	if Effects.Originals[inst][prop] == nil then
		Effects.Originals[inst][prop] = current
	end
	Effects.Applied[inst] = Effects.Applied[inst] or {}
	Effects.Applied[inst][prop] = Effects.Applied[inst][prop] or {}
	Effects.Applied[inst][prop][group] = true

	pcall(function() inst[prop] = value end)
end

function Effects.RestoreGroup(group)
	for inst, props in pairs(Effects.Applied) do
		for prop, groups in pairs(props) do
			if groups[group] then
				groups[group] = nil
				if next(groups) == nil then -- không còn nhóm nào khác đang dùng property này
					local original = Effects.Originals[inst] and Effects.Originals[inst][prop]
					if original ~= nil and inst.Parent ~= nil then
						pcall(function() inst[prop] = original end)
					end
					props[prop] = nil
				end
			end
		end
	end
end

local function IsInLocalCharacter(inst)
	local char = LocalPlayer.Character
	return char and inst:IsDescendantOf(char) or false
end

local PARTICLE_CLASSES = { "ParticleEmitter", "Trail", "Beam", "Fire", "Smoke", "Sparkles" }
local function IsParticleClass(inst)
	for _, className in ipairs(PARTICLE_CLASSES) do
		if inst:IsA(className) then return true end
	end
	return false
end

local particleConn = nil
local function UpdateParticleWatcher()
	local need = Effects.Active.FPSBoost or Effects.Active.LowGFX
	if need and not particleConn then
		particleConn = Track(Workspace.DescendantAdded:Connect(function(inst)
			if IsParticleClass(inst) and not IsInLocalCharacter(inst) then
				local group = Effects.Active.FPSBoost and "FPSBoost" or "LowGFX"
				Effects.ApplyProp(group, inst, "Enabled", false)
			end
		end))
	elseif not need and particleConn then
		particleConn:Disconnect()
		particleConn = nil
	end
end

function Effects.SetFPSBoost(on)
	Effects.Active.FPSBoost = on
	if on then
		Effects.ApplyProp("FPSBoost", Lighting, "GlobalShadows", false)
		for _, inst in ipairs(Workspace:GetDescendants()) do
			if IsInLocalCharacter(inst) then
				-- bỏ qua nhân vật của chính mình
			elseif IsParticleClass(inst) then
				Effects.ApplyProp("FPSBoost", inst, "Enabled", false)
			elseif inst:IsA("Light") then
				Effects.ApplyProp("FPSBoost", inst, "Shadows", false)
			end
		end
	else
		Effects.RestoreGroup("FPSBoost")
	end
	UpdateParticleWatcher()
end

function Effects.SetFixLag(on)
	Effects.Active.FixLag = on
	if on then
		-- Tắt post-effect nặng trong Lighting (Bloom/Blur/SunRays/DoF)
		for _, child in ipairs(Lighting:GetChildren()) do
			if child:IsA("PostEffect") then
				Effects.ApplyProp("FixLag", child, "Enabled", false)
			end
		end
		for _, inst in ipairs(Workspace:GetDescendants()) do
			if IsInLocalCharacter(inst) then
				-- giữ nguyên mặt/trang phục nhân vật
			elseif inst:IsA("Decal") or inst:IsA("Texture") then
				Effects.ApplyProp("FixLag", inst, "Transparency", 1)
			elseif inst:IsA("BasePart") then
				Effects.ApplyProp("FixLag", inst, "CastShadow", false)
			end
		end
	else
		Effects.RestoreGroup("FixLag")
	end
end

function Effects.SetLowGraphics(on)
	Effects.Active.LowGFX = on
	if on then
		Effects.ApplyProp("LowGFX", Lighting, "GlobalShadows", false)
		Effects.ApplyProp("LowGFX", Lighting, "EnvironmentDiffuseScale", 0)
		Effects.ApplyProp("LowGFX", Lighting, "EnvironmentSpecularScale", 0)
		local terrain = Workspace:FindFirstChildOfClass("Terrain")
		if terrain then
			Effects.ApplyProp("LowGFX", terrain, "WaterWaveSize", 0)
			Effects.ApplyProp("LowGFX", terrain, "WaterWaveSpeed", 0)
			Effects.ApplyProp("LowGFX", terrain, "WaterReflectance", 0)
		end
		for _, inst in ipairs(Workspace:GetDescendants()) do
			if IsParticleClass(inst) and not IsInLocalCharacter(inst) then
				Effects.ApplyProp("LowGFX", inst, "Enabled", false)
			end
		end
	else
		Effects.RestoreGroup("LowGFX")
	end
	UpdateParticleWatcher()
end

function Effects.RestoreAll()
	for _, group in ipairs({ "FPSBoost", "FixLag", "LowGFX" }) do
		Effects.Active[group] = false
		Effects.RestoreGroup(group)
	end
	UpdateParticleWatcher()
end

--// ══════════════════════ 8. BUILD UI ══════════════════════
local Gui, SideBar, MainMenu, SysInfo, DetailPanel, FloatingBtn
local UIRefs = {}          -- label/bar cần cập nhật động
local ToggleVisuals = {}   -- [key] = function(on) để đồng bộ công tắc
local CurrentDetailMode = nil
local SetStatus -- forward declare

local function PanelBase(name, size, position)
	local f = Create("Frame", {
		Name = name, Size = size, Position = position,
		BackgroundColor3 = C.Carbon, BackgroundTransparency = 0.07,
		BorderSizePixel = 0, Active = true, ClipsDescendants = true,
	}, Gui)
	AddCorner(f, 12)
	AddStroke(f, C.Red, 1.4, 0.15)
	return f
end

local function HeaderBar(parent, iconKind, title, subtitle, onClose)
	local header = Create("Frame", {
		Size = UDim2.new(1, 0, 0, 50), BackgroundColor3 = C.Panel,
		BackgroundTransparency = 0.25, BorderSizePixel = 0, Active = true,
	}, parent)
	AddCorner(header, 12)
	-- che góc bo dưới của header cho liền panel
	Box(header, UDim2.new(0, 0, 1, -12), UDim2.new(1, 0, 0, 12), C.Panel, 0).BackgroundTransparency = 0.25
	Box(header, UDim2.new(0, 0, 1, -1), UDim2.new(1, 0, 0, 1), C.RedDark, 0)

	local icon = Icon.Create(iconKind, header, 30, C.Red)
	icon.Position = UDim2.new(0, 10, 0, 10)

	Label(header, UDim2.new(0, 48, 0, subtitle and 5 or 12), UDim2.new(1, -96, 0, 22),
		title, 15, C.White, true)
	if subtitle then
		Label(header, UDim2.new(0, 48, 0, 26), UDim2.new(1, -96, 0, 16),
			subtitle, 9, C.Gray, false)
	end

	local closeBtn = Create("TextButton", {
		Position = UDim2.new(1, -38, 0, 10), Size = UDim2.fromOffset(28, 28),
		BackgroundTransparency = 1, Text = "✕", Font = Enum.Font.GothamBold,
		TextSize = 16, TextColor3 = C.RedSoft, AutoButtonColor = false,
	}, header)
	Track(closeBtn.MouseButton1Click:Connect(onClose))
	return header
end

-- Hàng có công tắc (FPS BOOST / FIX LAG / LOW GRAPHICS)
local function ToggleRow(parent, key, iconKind, title, desc, onChanged)
	local row = Create("Frame", {
		Size = UDim2.new(1, 0, 0, 42), BackgroundColor3 = C.Card,
		BackgroundTransparency = 0.1, BorderSizePixel = 0, LayoutOrder = math.random(1, 9999),
	}, parent)
	AddCorner(row, 9)
	AddStroke(row, C.CardLine, 1, 0.45)

	local icon = Icon.Create(iconKind, row, 26, C.Red)
	icon.Position = UDim2.new(0, 8, 0, 8)
	Label(row, UDim2.new(0, 42, 0, 4), UDim2.new(1, -100, 0, 18), title, 12, C.White, true)
	Label(row, UDim2.new(0, 42, 0, 21), UDim2.new(1, -100, 0, 15), desc, 10, C.Gray, false)

	local switch = Create("TextButton", {
		Position = UDim2.new(1, -54, 0.5, -11), Size = UDim2.fromOffset(46, 22),
		BackgroundColor3 = C.TrackOff, Text = "", AutoButtonColor = false,
	}, row)
	AddCorner(switch, 11)
	local knob = Box(switch, UDim2.new(0, 2, 0.5, -8), UDim2.fromOffset(16, 16), C.White, 8)

	local function Visual(on)
		switch.BackgroundColor3 = on and C.Red or C.TrackOff
		knob.Position = on and UDim2.new(1, -18, 0.5, -8) or UDim2.new(0, 2, 0.5, -8)
	end
	ToggleVisuals[key] = Visual
	Visual(false)

	Track(switch.MouseButton1Click:Connect(function()
		local newValue = not State[key]
		State[key] = newValue
		Visual(newValue)
		pcall(onChanged, newValue) -- lỗi ở effect không được làm sập UI
		-- Đồng bộ trạng thái Game Mode ở footer
		State.GameMode = State.FPSBoost and State.FixLag and State.LowGFX
		if UIRefs.GameModeValue then
			UIRefs.GameModeValue.Text = State.GameMode and "ULTRA PERFORMANCE" or "STANDARD"
			UIRefs.GameModeValue.TextColor3 = State.GameMode and C.RedSoft or C.Gray
		end
	end))
	return row
end

-- Hàng điều hướng (NETWORK / SCRIPT / DEVICE) có mũi tên ">"
local function NavRow(parent, iconKind, title, desc, onClick)
	local row = Create("TextButton", {
		Size = UDim2.new(1, 0, 0, 42), BackgroundColor3 = C.Card,
		BackgroundTransparency = 0.1, BorderSizePixel = 0, Text = "",
		AutoButtonColor = false, LayoutOrder = math.random(1, 9999),
	}, parent)
	AddCorner(row, 9)
	AddStroke(row, C.CardLine, 1, 0.45)

	local icon = Icon.Create(iconKind, row, 26, C.Red)
	icon.Position = UDim2.new(0, 8, 0, 8)
	Label(row, UDim2.new(0, 42, 0, 4), UDim2.new(1, -80, 0, 18), title, 12, C.White, true)
	Label(row, UDim2.new(0, 42, 0, 21), UDim2.new(1, -80, 0, 15), desc, 10, C.Gray, false)
	Label(row, UDim2.new(1, -30, 0, 0), UDim2.fromOffset(22, 42), "›", 24, C.White, true, Enum.TextXAlignment.Center)

	Track(row.MouseButton1Click:Connect(onClick))
	return row
end

local function SetToggle(key, value)
	State[key] = value
	if ToggleVisuals[key] then ToggleVisuals[key](value) end
end

local function SetGameMode(on)
	State.GameMode = on
	SetToggle("FPSBoost", on)
	SetToggle("FixLag", on)
	SetToggle("LowGFX", on)
	pcall(Effects.SetFPSBoost, on)
	pcall(Effects.SetFixLag, on)
	pcall(Effects.SetLowGraphics, on)
	if UIRefs.GameModeValue then
		UIRefs.GameModeValue.Text = on and "ULTRA PERFORMANCE" or "STANDARD"
		UIRefs.GameModeValue.TextColor3 = on and C.RedSoft or C.Gray
	end
	if SetStatus then
		SetStatus(on and "GAME MODE: ULTRA PERFORMANCE — đã bật toàn bộ tối ưu."
			or "GAME MODE tắt — đã khôi phục trạng thái đồ họa gốc.")
	end
end

-- ───────── 8.1 Thanh công cụ cạnh trái ─────────
local function SideBarButton(parent, y, iconKind, tooltip, onClick, iconColor)
	local btn = Create("TextButton", {
		Position = UDim2.new(0.5, -19, 0, y), Size = UDim2.fromOffset(38, 38),
		BackgroundColor3 = C.Panel, BackgroundTransparency = 0.35,
		Text = "", AutoButtonColor = false, Name = tooltip,
	}, parent)
	AddCorner(btn, 9)
	AddStroke(btn, C.RedDark, 1, 0.35)
	local icon = Icon.Create(iconKind, btn, 24, iconColor or C.White)
	icon.Position = UDim2.new(0.5, -12, 0.5, -12)
	Track(btn.MouseButton1Click:Connect(onClick))
	return btn
end

local function BuildSideBar()
	SideBar = PanelBase("SideBar", UDim2.fromOffset(50, 300), UDim2.new(0, 8, 0.5, -150))
	SideBar.ClipsDescendants = false

	-- Logo Roblox cách điệu (ô vuông trắng xoay 45° có lỗ giữa)
	local logoBtn = Create("TextButton", {
		Position = UDim2.new(0.5, -19, 0, 8), Size = UDim2.fromOffset(38, 38),
		BackgroundTransparency = 1, Text = "", AutoButtonColor = false,
	}, SideBar)
	local sq = Box(logoBtn, UDim2.new(0.5, -8, 0.5, -8), UDim2.fromOffset(16, 16), C.White, 2, 45)
	Box(sq, UDim2.new(0.5, -3, 0.5, -3), UDim2.fromOffset(6, 6), C.Carbon, 1)
	Track(logoBtn.MouseButton1Click:Connect(function()
		if MainMenu then MainMenu.Visible = not MainMenu.Visible end
	end))

	Box(SideBar, UDim2.new(0, 8, 0, 52), UDim2.new(1, -16, 0, 1), C.RedDark, 0)

	SideBarButton(SideBar, 60, "EyeLogo", "GameMode", function()
		SetGameMode(not State.GameMode)
	end, C.Red)
	SideBarButton(SideBar, 106, "Gamepad", "OpenMenu", function()
		MainMenu.Visible = not MainMenu.Visible
	end)
	SideBarButton(SideBar, 152, "Chart", "Performance", function()
		SysInfo.Visible = not SysInfo.Visible
	end)
	SideBarButton(SideBar, 198, "Gear", "Settings", function()
		-- OpenDetail được khai báo ở phần 8.4 (gọi qua UIRefs để tránh lỗi thứ tự)
		if UIRefs.OpenDetail then UIRefs.OpenDetail("Settings") end
	end)

	-- Nút thu gọn thanh công cụ → chỉ còn 1 nút tròn nhỏ (không che game)
	local collapse = Create("TextButton", {
		Position = UDim2.new(0.5, -14, 1, -38), Size = UDim2.fromOffset(28, 28),
		BackgroundTransparency = 1, Text = "‹", Font = Enum.Font.GothamBold,
		TextSize = 20, TextColor3 = C.RedSoft, AutoButtonColor = false,
	}, SideBar)
	Track(collapse.MouseButton1Click:Connect(function()
		SideBar.Visible = false
		MainMenu.Visible = false
		FloatingBtn.Visible = true
	end))

	-- Nút nổi khi đã thu gọn
	FloatingBtn = Create("TextButton", {
		Name = "FloatingBtn", Size = UDim2.fromOffset(42, 42),
		Position = UDim2.new(0, 6, 0.5, -21), BackgroundColor3 = C.Carbon,
		BackgroundTransparency = 0.1, Text = "›", Font = Enum.Font.GothamBold,
		TextSize = 22, TextColor3 = C.RedSoft, AutoButtonColor = false, Visible = false,
	}, Gui)
	AddCorner(FloatingBtn, 12)
	AddStroke(FloatingBtn, C.Red, 1.4, 0.15)
	Track(FloatingBtn.MouseButton1Click:Connect(function()
		FloatingBtn.Visible = false
		SideBar.Visible = true
	end))
	Drag.Make(FloatingBtn, FloatingBtn)

	Drag.Make(SideBar, SideBar)
end

-- ───────── 8.2 Menu Gaming Overlay ─────────
local function BuildMainMenu()
	MainMenu = PanelBase("MainMenu", UDim2.fromOffset(272, 404), UDim2.new(0, 66, 0.5, -202))
	MainMenu.Visible = false
	Create("UIScale", {}, MainMenu).Name = "ResponsiveScale"

	local header = HeaderBar(MainMenu, "EyeLogo", "GAMING OVERLAY", "ROBLOX OPTIMIZATION", function()
		MainMenu.Visible = false
	end)
	Drag.Make(MainMenu, header)

	local rows = Create("Frame", {
		Position = UDim2.new(0, 10, 0, 58), Size = UDim2.new(1, -20, 0, 280),
		BackgroundTransparency = 1, BorderSizePixel = 0,
	}, MainMenu)
	local layout = Create("UIListLayout", {
		Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder,
	}, rows)

	ToggleRow(rows, "FPSBoost", "Rocket", "FPS BOOST", "Tăng FPS", function(on)
		Effects.SetFPSBoost(on)
		SetStatus(on and "FPS BOOST bật: tắt particle/light shadow ngoài nhân vật."
			or "FPS BOOST tắt: đã khôi phục hiệu ứng gốc.")
	end).LayoutOrder = 1

	ToggleRow(rows, "FixLag", "Bolt", "FIX LAG", "Giảm Lag", function(on)
		Effects.SetFixLag(on)
		SetStatus(on and "FIX LAG bật: tắt post-effect, decal/texture phụ và cast shadow."
			or "FIX LAG tắt: đã khôi phục trạng thái gốc.")
	end).LayoutOrder = 2

	ToggleRow(rows, "LowGFX", "Monitor", "LOW GRAPHICS", "Giảm Đồ Họa", function(on)
		Effects.SetLowGraphics(on)
		SetStatus(on and "LOW GRAPHICS bật. Lưu ý: đặt thêm Graphics Quality = 1 trong Settings của Roblox (API không cho script đổi)."
			or "LOW GRAPHICS tắt: đã khôi phục Lighting/Terrain gốc.")
	end).LayoutOrder = 3

	NavRow(rows, "Wifi", "NETWORK MONITOR", "Theo Dõi Mạng", function()
		if UIRefs.OpenDetail then UIRefs.OpenDetail("Network") end
	end).LayoutOrder = 4

	NavRow(rows, "Script", "SCRIPT MANAGER", "Quản Lý Script", function()
		if UIRefs.OpenDetail then UIRefs.OpenDetail("Scripts") end
	end).LayoutOrder = 5

	NavRow(rows, "Chip", "DEVICE MONITOR", "Theo Dõi Thiết Bị", function()
		if UIRefs.OpenDetail then UIRefs.OpenDetail("Device") end
	end).LayoutOrder = 6

	-- Dòng trạng thái (thay cho Toast — không tạo thêm cửa sổ gây tốn tài nguyên)
	UIRefs.StatusLabel = Label(MainMenu, UDim2.new(0, 12, 1, -62), UDim2.new(1, -24, 0, 14),
		"Sẵn sàng. Kéo header để di chuyển bảng.", 9, C.Gray, false)
	UIRefs.StatusLabel.TextWrapped = true

	-- Footer GAME MODE (bấm vào để bật/tắt nhanh cả 3 tối ưu)
	local footer = Create("TextButton", {
		Position = UDim2.new(0, 10, 1, -44), Size = UDim2.new(1, -20, 0, 36),
		BackgroundColor3 = C.Panel, BackgroundTransparency = 0.2,
		BorderSizePixel = 0, Text = "", AutoButtonColor = false,
	}, MainMenu)
	AddCorner(footer, 9)
	AddStroke(footer, C.RedDark, 1, 0.3)
	local fIcon = Icon.Create("EyeLogo", footer, 26, C.Red)
	fIcon.Position = UDim2.new(0, 8, 0, 5)
	Label(footer, UDim2.new(0, 42, 0, 3), UDim2.new(1, -50, 0, 16), "GAME MODE", 12, C.RedSoft, true)
	UIRefs.GameModeValue = Label(footer, UDim2.new(0, 42, 0, 18), UDim2.new(1, -50, 0, 14),
		"STANDARD", 9, C.Gray, false)
	Track(footer.MouseButton1Click:Connect(function()
		SetGameMode(not State.GameMode)
	end))
end

function SetStatus(text)
	if UIRefs.StatusLabel then UIRefs.StatusLabel.Text = text end
end

-- ───────── 8.3 Bảng System Information ─────────
local function CreateCard(parent, x, y, w, h, iconKind, title, iconColor)
	local card = Create("Frame", {
		Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = C.Card, BackgroundTransparency = 0.08,
		BorderSizePixel = 0, Active = false,
	}, parent)
	AddCorner(card, 9)
	AddStroke(card, C.CardLine, 1, 0.4)
	local icon = Icon.Create(iconKind, card, 22, iconColor or C.BlueSoft)
	icon.Position = UDim2.new(0, 8, 0, 7)
	Label(card, UDim2.new(0, 36, 0, 8), UDim2.new(1, -42, 0, 18), title, 11, C.White, true)
	return card
end

local function ProgressBar(parent, y, color)
	local trackBar = Box(parent, UDim2.new(0, 10, 0, y), UDim2.new(1, -20, 0, 7), C.TrackOff, 3)
	local fill = Box(trackBar, UDim2.fromOffset(0, 0), UDim2.fromScale(0, 1), color, 3)
	return fill
end

local function BuildSysInfo()
	SysInfo = PanelBase("SysInfo", UDim2.fromOffset(524, 306), UDim2.new(0.5, -262, 0.5, -153))
	SysInfo.Visible = false
	Create("UIScale", {}, SysInfo).Name = "ResponsiveScale"

	local header = HeaderBar(SysInfo, "Chart", "SYSTEM INFORMATION", nil, function()
		SysInfo.Visible = false
	end)
	Drag.Make(SysInfo, header)

	local X1, X2, X3, CW = 12, 182, 352, 160

	-- FPS
	local fpsCard = CreateCard(SysInfo, X1, 58, CW, 100, "Monitor", "FPS")
	UIRefs.FPSValue = Label(fpsCard, UDim2.new(0, 10, 0, 32), UDim2.fromOffset(70, 36), "0", 30, C.Red, true)
	Label(fpsCard, UDim2.new(0, 82, 0, 44), UDim2.fromOffset(40, 20), "FPS", 12, C.Gray, true)
	UIRefs.FPSBars = {}
	local barsHolder = Create("Frame", {
		Position = UDim2.new(0, 10, 1, -26), Size = UDim2.new(1, -20, 0, 18),
		BackgroundTransparency = 1, BorderSizePixel = 0, ClipsDescendants = true,
	}, fpsCard)
	for i = 1, CONFIG.FpsHistoryMax do
		local barW = (140 - (CONFIG.FpsHistoryMax - 1)) / CONFIG.FpsHistoryMax
		local b = Box(barsHolder, UDim2.new(0, (i - 1) * (barW + 1), 1, -2), UDim2.fromOffset(barW, 2), C.Red, 1)
		b.AnchorPoint = Vector2.new(0, 1)
		b.Position = UDim2.new(0, (i - 1) * (barW + 1), 1, 0)
		UIRefs.FPSBars[i] = b
	end
	UIRefs.FpsHistory = {}

	-- NETWORK
	local netCard = CreateCard(SysInfo, X2, 58, CW, 100, "Wifi", "NETWORK", C.White)
	Label(netCard, UDim2.new(0, 10, 0, 34), UDim2.fromOffset(52, 20), "Ping:", 13, C.White, false)
	UIRefs.PingValue = Label(netCard, UDim2.new(0, 62, 0, 32), UDim2.fromOffset(90, 24), "-- ms", 16, C.Green, true)
	UIRefs.BandwidthValue = Label(netCard, UDim2.new(0, 10, 0, 58), UDim2.new(1, -20, 0, 16),
		"↓ --   ↑ --", 10, C.Gray, false)
	UIRefs.SignalBars = {}
	for i = 1, 5 do
		local h = 4 + i * 3
		UIRefs.SignalBars[i] = Box(netCard, UDim2.new(0, 10 + (i - 1) * 9, 1, -8 - h), UDim2.fromOffset(6, h), C.Green, 1)
		UIRefs.SignalBars[i].AnchorPoint = Vector2.new(0, 0)
	end

	-- SCRIPT STATUS
	local scriptCard = CreateCard(SysInfo, X3, 58, CW, 100, "Script", "SCRIPT STATUS", C.BlueSoft)
	local main = CONFIG.ScriptRegistry[1]
	UIRefs.ScriptName = Label(scriptCard, UDim2.new(0, 10, 0, 32), UDim2.new(1, -20, 0, 28),
		main and main.Name or "None", 20, C.White, true)
	local dot = Box(scriptCard, UDim2.new(0, 10, 0, 68), UDim2.fromOffset(8, 8), C.Green, 4)
	dot.AnchorPoint = Vector2.new(0, 0)
	UIRefs.ScriptStatus = Label(scriptCard, UDim2.new(0, 24, 0, 62), UDim2.new(1, -34, 0, 18),
		main and (main.Status .. "...") or "Not registered", 11, C.Green, true)

	-- CPU / TEMPERATURE / MEMORY — trung thực theo API Roblox
	local cpuCard = CreateCard(SysInfo, X1, 166, CW, 82, "Chip", "CPU USAGE")
	UIRefs.CPUValue = Label(cpuCard, UDim2.new(0, 10, 0, 30), UDim2.new(1, -20, 0, 26), "N/A", 20, C.White, true)
	Label(cpuCard, UDim2.new(0, 10, 0, 54), UDim2.new(1, -20, 0, 12), "Roblox không cấp % CPU cho LocalScript", 8, C.GrayDark, false)
	UIRefs.CPUBar = ProgressBar(cpuCard, 68, C.Yellow)

	local tempCard = CreateCard(SysInfo, X2, 166, CW, 82, "Temp", "TEMPERATURE", C.Red)
	UIRefs.TempValue = Label(tempCard, UDim2.new(0, 10, 0, 30), UDim2.new(1, -20, 0, 26), "N/A", 20, C.White, true)
	Label(tempCard, UDim2.new(0, 10, 0, 54), UDim2.new(1, -20, 0, 12), "Không có API nhiệt độ thiết bị", 8, C.GrayDark, false)
	UIRefs.TempBar = ProgressBar(tempCard, 68, C.Orange)

	local memCard = CreateCard(SysInfo, X3, 166, CW, 82, "Ram", "MEMORY (RAM)", C.BlueSoft)
	UIRefs.MemoryValue = Label(memCard, UDim2.new(0, 10, 0, 30), UDim2.new(1, -20, 0, 26), "--- MB", 18, C.White, true)
	Label(memCard, UDim2.new(0, 10, 0, 54), UDim2.new(1, -20, 0, 12), "Bộ nhớ Luau — tổng RAM máy: N/A", 8, C.GrayDark, false)
	UIRefs.MemoryBar = ProgressBar(memCard, 68, C.Purple)

	-- PERFORMANCE (đánh giá suy ra từ FPS + Ping thật)
	local perf = Create("Frame", {
		Position = UDim2.fromOffset(12, 256), Size = UDim2.new(1, -24, 0, 38),
		BackgroundColor3 = C.Card, BackgroundTransparency = 0.08, BorderSizePixel = 0,
	}, SysInfo)
	AddCorner(perf, 9)
	AddStroke(perf, C.CardLine, 1, 0.4)
	local check = Icon.Create("Check", perf, 24, C.Green)
	check.Position = UDim2.new(0, 8, 0, 7)
	Label(perf, UDim2.new(0, 40, 0, 2), UDim2.fromOffset(120, 14), "PERFORMANCE", 9, C.Gray, true)
	UIRefs.PerfRating = Label(perf, UDim2.new(0, 40, 0, 15), UDim2.fromOffset(130, 20), "—", 15, C.Green, true)
	UIRefs.PerfSegments = {}
	for i = 1, 5 do
		UIRefs.PerfSegments[i] = Box(perf, UDim2.new(1, -170 + (i - 1) * 32, 0.5, -5), UDim2.fromOffset(26, 10), C.TrackOff, 2, -12)
	end
end

-- ───────── 8.4 Bảng chi tiết (Network / Scripts / Device / Settings) ─────────
local function DetailRow(parent, leftText, rightText, rightColor)
	local row = Create("Frame", {
		Size = UDim2.new(1, 0, 0, 30), BackgroundColor3 = C.Card,
		BackgroundTransparency = 0.15, BorderSizePixel = 0,
	}, parent)
	AddCorner(row, 7)
	Label(row, UDim2.new(0, 10, 0, 0), UDim2.new(0.55, -10, 1, 0), leftText, 11, C.Gray, false)
	local r = Label(row, UDim2.new(0.55, 0, 0, 0), UDim2.new(0.45, -10, 1, 0),
		rightText, 11, rightColor or C.White, true, Enum.TextXAlignment.Right)
	r.TextWrapped = true
	return r
end

local function ActionRow(parent, text, onClick)
	local btn = Create("TextButton", {
		Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = C.Card,
		BackgroundTransparency = 0.1, BorderSizePixel = 0, Text = "",
		AutoButtonColor = false,
	}, parent)
	AddCorner(btn, 7)
	AddStroke(btn, C.CardLine, 1, 0.4)
	Label(btn, UDim2.new(0, 10, 0, 0), UDim2.new(1, -20, 1, 0), text, 11, C.White, true)
	Track(btn.MouseButton1Click:Connect(onClick))
	return btn
end

local function GetBandwidthText()
	-- Chỉ đọc khi Stats.Network thật sự expose dữ liệu cho client; còn lại trả N/A.
	local ok, result = pcall(function()
		local network = Stats:FindFirstChild("Network")
		local serverStats = network and network:FindFirstChild("ServerStatsItem")
		if not serverStats then return nil end
		local recv = serverStats:FindFirstChild("Data Received")
		local sent = serverStats:FindFirstChild("Data Sent")
		if recv and sent then
			return "↓ " .. recv:GetValueString() .. "   ↑ " .. sent:GetValueString()
		end
		return nil
	end)
	if ok and result then return result end
	return "↓ N/A   ↑ N/A (API không cung cấp)"
end

local function GetMemoryMb()
	local ok, mb = pcall(function() return Stats:GetTotalMemoryUsageMb() end)
	if ok and type(mb) == "number" and mb > 0 then return math.floor(mb) end
	local ok2, kb = pcall(gcinfo) -- fallback: bộ nhớ Luau (KB)
	if ok2 and type(kb) == "number" then return math.floor(kb / 1024) end
	return nil
end

local function OpenDetail(mode)
	CurrentDetailMode = mode
	DetailPanel.Visible = true

	-- Xóa nội dung cũ (giữ lại Header + vùng chứa)
	local content = DetailPanel:FindFirstChild("Content")
	if content then content:Destroy() end
	content = Create("Frame", {
		Name = "Content", Position = UDim2.new(0, 10, 0, 58),
		Size = UDim2.new(1, -20, 1, -68), BackgroundTransparency = 1, BorderSizePixel = 0,
	}, DetailPanel)
	Create("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, content)

	local titleLabel = DetailPanel:FindFirstChild("DetailTitle", true)
	local titles = {
		Network = "NETWORK MONITOR", Scripts = "SCRIPT MANAGER",
		Device = "DEVICE MONITOR", Settings = "SETTINGS",
	}
	if titleLabel then titleLabel.Text = titles[mode] or mode end

	if mode == "Network" then
		local pingOk, pingSec = pcall(function() return LocalPlayer:GetNetworkPing() end)
		local ping = pingOk and math.floor(pingSec * 1000) or 0
		UIRefs.DetailPing = DetailRow(content, "Ping hiện tại", ping .. " ms", ping <= 100 and C.Green or C.Yellow)
		DetailRow(content, "Trạng thái kết nối", ping > 0 and "Connected" or "Unknown", C.Green)
		DetailRow(content, "Băng thông", GetBandwidthText(), C.Gray)
		DetailRow(content, "Server Region", "N/A — Roblox không cung cấp", C.GrayDark)
		local note = Label(content, UDim2.new(0, 2, 0, 0), UDim2.new(1, -4, 0, 44),
			"Ping cập nhật trực tiếp tại bảng System Information (biểu tượng biểu đồ).", 9, C.GrayDark, false)
		note.TextWrapped = true

	elseif mode == "Scripts" then
		for _, entry in ipairs(CONFIG.ScriptRegistry) do
			local color = entry.Status == "Running" and C.Green or C.Yellow
			DetailRow(content, entry.Name .. "  v" .. (entry.Version or "?"), "● " .. entry.Status, color)
		end
		local note = Label(content, UDim2.new(0, 2, 0, 0), UDim2.new(1, -4, 0, 52),
			"Danh sách khai báo trong CONFIG.ScriptRegistry. Roblox không có API liệt kê script đang chạy — hãy sửa trong code theo dự án của bạn.", 9, C.GrayDark, false)
		note.TextWrapped = true

	elseif mode == "Device" then
		local cam = Workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.zero
		DetailRow(content, "Màn hình (Viewport)", string.format("%d × %d", math.floor(vp.X), math.floor(vp.Y)))
		DetailRow(content, "Cảm ứng (Touch)", UserInputService.TouchEnabled and "Có" or "Không")
		DetailRow(content, "Bàn phím", UserInputService.KeyboardEnabled and "Có" or "Không")
		DetailRow(content, "Tay cầm (Gamepad)", UserInputService.GamepadEnabled and "Có" or "Không")
		local mem = GetMemoryMb()
		DetailRow(content, "Bộ nhớ Luau", mem and (mem .. " MB") or "N/A")
		DetailRow(content, "CPU Usage", "N/A — API không hỗ trợ", C.GrayDark)
		DetailRow(content, "Nhiệt độ thiết bị", "N/A — API không hỗ trợ", C.GrayDark)
		DetailRow(content, "Tổng RAM thiết bị", "N/A — API không hỗ trợ", C.GrayDark)

	elseif mode == "Settings" then
		ActionRow(content, "Đặt lại vị trí giao diện", function()
			SideBar.Position = UDim2.new(0, 8, 0.5, -150)
			MainMenu.Position = UDim2.new(0, 66, 0.5, -202)
			if UIRefs.ResetSysInfoPos then UIRefs.ResetSysInfoPos() end
			DetailPanel.Position = UDim2.new(0.5, -155, 0.5, -140)
			SetStatus("Đã đặt lại vị trí toàn bộ giao diện.")
		end)
		ActionRow(content, "Tắt toàn bộ tối ưu (khôi phục gốc)", function()
			SetGameMode(false)
		end)
		ActionRow(content, "Ẩn Menu + System Information", function()
			MainMenu.Visible = false
			SysInfo.Visible = false
			DetailPanel.Visible = false
			CurrentDetailMode = nil
		end)
		ActionRow(content, "Tắt Overlay hoàn toàn (Destroy)", function()
			if UIRefs.DestroyOverlay then UIRefs.DestroyOverlay() end
		end)
		local note = Label(content, UDim2.new(0, 2, 0, 0), UDim2.new(1, -4, 0, 40),
			"Phím tắt (PC): F6 = ẩn/hiện thanh công cụ • F7 = Menu • F8 = System Info.", 9, C.GrayDark, false)
		note.TextWrapped = true
	end
end

local function BuildDetailPanel()
	DetailPanel = PanelBase("DetailPanel", UDim2.fromOffset(310, 280), UDim2.new(0.5, -155, 0.5, -140))
	DetailPanel.Visible = false
	Create("UIScale", {}, DetailPanel).Name = "ResponsiveScale"

	local header = HeaderBar(DetailPanel, "Gear", "DETAIL", nil, function()
		DetailPanel.Visible = false
		CurrentDetailMode = nil
	end)
	-- HeaderBar dùng title cố định; đổi lại thành label động
	for _, child in ipairs(header:GetChildren()) do
		if child:IsA("TextLabel") and child.Text == "DETAIL" then
			child.Name = "DetailTitle"
		end
	end
	Drag.Make(DetailPanel, header)
	UIRefs.OpenDetail = OpenDetail
end

--// ══════════════════════ 9. STATS MONITOR (chạy khi cần) ══════════════════════
local StatsMon = { Conn = nil, Accum = 0, Frames = 0, Tick = 0 }
local TextCache = setmetatable({}, { __mode = "k" }) -- key yếu: label bị Destroy sẽ tự được giải phóng

local function SetText(label, text)
	if label and TextCache[label] ~= text then
		TextCache[label] = text
		label.Text = text
	end
end

local function RefreshStats()
	-- Ping thật
	local pingOk, pingSec = pcall(function() return LocalPlayer:GetNetworkPing() end)
	local pingMs = pingOk and math.floor(pingSec * 1000) or 0
	State.PingMs = pingMs
	State.FPS = StatsMon.FPS or State.FPS

	if SysInfo.Visible then
		SetText(UIRefs.FPSValue, tostring(State.FPS))

		-- Biểu đồ FPS mini (cột)
		local hist = UIRefs.FpsHistory
		table.insert(hist, State.FPS)
		if #hist > CONFIG.FpsHistoryMax then table.remove(hist, 1) end
		for i, bar in ipairs(UIRefs.FPSBars) do
			local v = hist[i] or 0
			local h = math.clamp(2 + (v / 120) * 16, 2, 18)
			bar.Size = UDim2.new(bar.Size.X.Scale, bar.Size.X.Offset, 0, h)
		end

		local pingColor = pingMs <= 80 and C.Green or (pingMs <= 160 and C.Yellow or C.Red)
		SetText(UIRefs.PingValue, pingMs .. " ms")
		UIRefs.PingValue.TextColor3 = pingColor
		SetText(UIRefs.BandwidthValue, GetBandwidthText())

		local litBars = pingMs <= 60 and 5 or (pingMs <= 100 and 4 or (pingMs <= 160 and 3 or (pingMs <= 250 and 2 or 1)))
		for i, bar in ipairs(UIRefs.SignalBars) do
			bar.BackgroundColor3 = i <= litBars and pingColor or C.TrackOff
		end

		local mem = GetMemoryMb()
		if mem then
			SetText(UIRefs.MemoryValue, mem .. " MB")
			UIRefs.MemoryBar.Size = UDim2.fromScale(math.clamp(mem / CONFIG.MemoryBarScaleMb, 0.02, 1), 1)
		end

		-- Đánh giá hiệu suất suy ra từ FPS + Ping THẬT (không bịa CPU/nhiệt độ)
		local score = 0
		if State.FPS >= 90 then score += 3 elseif State.FPS >= 55 then score += 2 elseif State.FPS >= 30 then score += 1 end
		if pingMs > 0 and pingMs <= 80 then score += 2 elseif pingMs <= 160 then score += 1 end
		local rating, rColor = "Poor", C.Red
		if score >= 5 then rating, rColor = "Excellent", C.Green
		elseif score >= 4 then rating, rColor = "Good", C.Green
		elseif score >= 2 then rating, rColor = "Fair", C.Yellow end
		SetText(UIRefs.PerfRating, rating)
		UIRefs.PerfRating.TextColor3 = rColor
		for i, seg in ipairs(UIRefs.PerfSegments) do
			seg.BackgroundColor3 = i <= score and rColor or C.TrackOff
		end
	end

	if CurrentDetailMode == "Network" and UIRefs.DetailPing then
		SetText(UIRefs.DetailPing, pingMs .. " ms")
	end
end

function StatsMon.Start()
	if StatsMon.Conn then return end
	StatsMon.Accum, StatsMon.Frames = 0, 0
	StatsMon.Conn = Track(RunService.Heartbeat:Connect(function(dt)
		StatsMon.Frames += 1
		StatsMon.Accum += dt
		if StatsMon.Accum >= CONFIG.UpdateInterval then
			StatsMon.FPS = math.floor(StatsMon.Frames / StatsMon.Accum + 0.5)
			StatsMon.Frames, StatsMon.Accum = 0, 0
			RefreshStats()
		end
	end))
end

function StatsMon.Stop()
	if StatsMon.Conn then
		StatsMon.Conn:Disconnect()
		StatsMon.Conn = nil
	end
end

-- Bật/tắt bộ đo theo trạng thái hiển thị (tiết kiệm tài nguyên tối đa)
local function UpdateStatsActivity()
	if SysInfo.Visible or DetailPanel.Visible then StatsMon.Start() else StatsMon.Stop() end
end

--// ══════════════════════ 10. RESPONSIVE + PHÍM TẮT ══════════════════════
local function ApplyResponsive()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	local scale = math.clamp(math.min(vp.X / 980, vp.Y / 430), 0.7, 1)
	for _, panel in ipairs({ MainMenu, SysInfo, DetailPanel }) do
		local s = panel and panel:FindFirstChild("ResponsiveScale")
		if s then s.Scale = scale end
	end
	if SysInfo then
		SysInfo.Position = UDim2.new(0.5, -262 * scale, 0.5, -153 * scale)
	end
end
UIRefs.ResetSysInfoPos = ApplyResponsive

--// ══════════════════════ 11. CLEANUP / DESTROY ══════════════════════
local function DestroyOverlay()
	if State.Destroyed then return end
	State.Destroyed = true
	StatsMon.Stop()
	pcall(Effects.RestoreAll) -- trả đồ họa về gốc trước khi biến mất
	DisconnectAll()
	if Gui then Gui:Destroy() end
end
UIRefs.DestroyOverlay = DestroyOverlay

--// ══════════════════════ 12. INIT ══════════════════════
local function Init()
	-- Dọn bản cũ nếu chạy lại (tránh trùng GUI khi test trong Studio)
	local old = GuiParent:FindFirstChild("GamingOverlayUI")
	if old then old:Destroy() end
	if GuiParent ~= PlayerGui then
		local old2 = PlayerGui:FindFirstChild("GamingOverlayUI")
		if old2 then old2:Destroy() end
	end

	Gui = Create("ScreenGui", {
		Name = "GamingOverlayUI", ResetOnSpawn = false, DisplayOrder = 10,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, IgnoreGuiInset = true,
	}, GuiParent)

	-- Mỗi bước bọc pcall riêng: 1 phần lỗi thì các phần còn lại vẫn hiện
	for name, fn in pairs({
		SideBar = BuildSideBar, MainMenu = BuildMainMenu,
		SysInfo = BuildSysInfo, DetailPanel = BuildDetailPanel,
	}) do
		local okB, errB = pcall(fn)
		if not okB then warn("[GamingOverlay] Lỗi khi dựng " .. name .. ": " .. tostring(errB)) end
	end
	pcall(ApplyResponsive)

	-- Theo dõi thay đổi kích thước màn hình / xoay máy
	local cam = Workspace.CurrentCamera
	if cam then
		Track(cam:GetPropertyChangedSignal("ViewportSize"):Connect(ApplyResponsive))
	end
	Track(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		local newCam = Workspace.CurrentCamera
		if newCam then
			Track(newCam:GetPropertyChangedSignal("ViewportSize"):Connect(ApplyResponsive))
			ApplyResponsive()
		end
	end))

	-- Cập nhật trạng thái đo khi mở/đóng bảng
	Track(SysInfo:GetPropertyChangedSignal("Visible"):Connect(UpdateStatsActivity))
	Track(DetailPanel:GetPropertyChangedSignal("Visible"):Connect(UpdateStatsActivity))

	-- Phím tắt cho PC (mobile dùng nút chạm như bình thường)
	Track(UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then return end
		if input.KeyCode == Enum.KeyCode.F6 then
			local show = not SideBar.Visible
			SideBar.Visible = show
			FloatingBtn.Visible = not show
			if not show then MainMenu.Visible = false end
		elseif input.KeyCode == Enum.KeyCode.F7 then
			MainMenu.Visible = not MainMenu.Visible
		elseif input.KeyCode == Enum.KeyCode.F8 then
			SysInfo.Visible = not SysInfo.Visible
		end
	end))

	-- Trong executor `script` = nil → phải kiểm tra, nếu không Init sẽ lỗi và UI biến mất
	if typeof(script) == "Instance" then
		Track(script.Destroying:Connect(function()
			StatsMon.Stop()
			pcall(Effects.RestoreAll)
			DisconnectAll()
			if Gui and Gui.Parent then Gui:Destroy() end
		end))
	end
end

local ok, err = pcall(Init)
if not ok then
	-- KHÔNG xóa GUI khi lỗi nữa (trước đây chính dòng này làm UI "biến mất")
	warn("[GamingOverlay] Lỗi khởi tạo: " .. tostring(err))
end
