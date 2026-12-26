-- Anti-AFK (ไฟล์เดียวจบ ไม่โหลดโค้ดจากภายนอก ไม่ส่งข้อมูลออก)

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local VirtualUser = game:GetService("VirtualUser")

local GUI_NAME = "SimpleAntiAfk"
local START_ENABLED = true -- true = เปิดทำงานทันทีที่รัน

local player = Players.LocalPlayer

-- เลือกที่วาง GUI ตามที่ executor รองรับ
local function getGuiParent()
	if type(gethui) == "function" then
		local ok, result = pcall(gethui)
		if ok and result then
			return result
		end
	end
	local ok, coreGui = pcall(function()
		local service = game:GetService("CoreGui")
		service:GetChildren() -- เช็กว่ามีสิทธิ์เข้าถึง
		return service
	end)
	if ok and coreGui then
		return coreGui
	end
	return player:WaitForChild("PlayerGui")
end

local guiParent = getGuiParent()

-- ถ้ารันซ้ำ ให้ลบตัวเก่าก่อน (ตัวเก่าจะหยุดทำงานเองผ่าน Destroying)
local old = guiParent:FindFirstChild(GUI_NAME)
if old then
	old:Destroy()
end

-- ---------- GUI ----------
local function create(className, props)
	local object = Instance.new(className)
	for key, value in pairs(props) do
		if key ~= "Parent" then
			object[key] = value
		end
	end
	object.Parent = props.Parent
	return object
end

local gui = create("ScreenGui", {
	Name = GUI_NAME,
	ResetOnSpawn = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})

local main = create("Frame", {
	Size = UDim2.new(0, 220, 0, 112),
	Position = UDim2.new(0, 20, 0.4, 0),
	BackgroundColor3 = Color3.fromRGB(35, 35, 40),
	BorderSizePixel = 0,
	Active = true,
	ClipsDescendants = true,
	Parent = gui,
})
create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = main })

local title = create("TextLabel", {
	Size = UDim2.new(1, -76, 0, 32),
	Position = UDim2.new(0, 12, 0, 0),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamBold,
	Text = "Anti-AFK",
	TextColor3 = Color3.fromRGB(255, 255, 255),
	TextSize = 14,
	TextXAlignment = Enum.TextXAlignment.Left,
	Parent = main,
})

local function headerButton(text, offset)
	return create("TextButton", {
		Size = UDim2.new(0, 32, 0, 32),
		Position = UDim2.new(1, offset, 0, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		Text = text,
		TextColor3 = Color3.fromRGB(200, 200, 200),
		TextSize = 16,
		Parent = main,
	})
end

local minimizeButton = headerButton("-", -64)
local closeButton = headerButton("X", -32)

local toggleButton = create("TextButton", {
	Size = UDim2.new(1, -24, 0, 40),
	Position = UDim2.new(0, 12, 0, 36),
	BorderSizePixel = 0,
	Font = Enum.Font.GothamBold,
	TextColor3 = Color3.fromRGB(255, 255, 255),
	TextSize = 16,
	Parent = main,
})
create("UICorner", { CornerRadius = UDim.new(0, 6), Parent = toggleButton })

local status = create("TextLabel", {
	Size = UDim2.new(1, -24, 0, 24),
	Position = UDim2.new(0, 12, 0, 82),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	TextColor3 = Color3.fromRGB(180, 180, 180),
	TextSize = 12,
	TextXAlignment = Enum.TextXAlignment.Left,
	Parent = main,
})

-- ---------- Anti-AFK ----------
local enabled = false
local blockedCount = 0
local idleConnection = nil

local function refresh()
	toggleButton.Text = enabled and "ON" or "OFF"
	toggleButton.BackgroundColor3 = enabled
		and Color3.fromRGB(40, 160, 90)
		or Color3.fromRGB(170, 60, 60)
	status.Text = "กัน AFK ไปแล้ว " .. blockedCount .. " ครั้ง"
end

local function onIdled()
	local ok, err = pcall(function()
		local camera = workspace.CurrentCamera
		VirtualUser:CaptureController()
		VirtualUser:Button2Down(Vector2.new(0, 0), camera.CFrame)
		task.wait(0.2)
		VirtualUser:Button2Up(Vector2.new(0, 0), camera.CFrame)
	end)
	if ok then
		blockedCount = blockedCount + 1
		refresh()
	else
		status.Text = "ผิดพลาด: ดูใน console (F9)"
		warn("[Anti-AFK] " .. tostring(err))
	end
end

local function setEnabled(value)
	enabled = value
	if idleConnection then
		idleConnection:Disconnect()
		idleConnection = nil
	end
	if enabled then
		idleConnection = player.Idled:Connect(onIdled)
	end
	refresh()
end

-- ---------- ปุ่ม ----------
toggleButton.Activated:Connect(function()
	setEnabled(not enabled)
end)

local minimized = false
minimizeButton.Activated:Connect(function()
	minimized = not minimized
	main.Size = UDim2.new(0, 220, 0, minimized and 32 or 112)
	minimizeButton.Text = minimized and "+" or "-"
end)

closeButton.Activated:Connect(function()
	gui:Destroy()
end)

-- ---------- ลากหน้าต่าง (เมาส์และจอสัมผัส) ----------
local dragInput, dragStart, startPosition

main.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		dragInput = input
		dragStart = input.Position
		startPosition = main.Position
	end
end)

local moveConnection = UserInputService.InputChanged:Connect(function(input)
	if not dragInput then
		return
	end
	local isMouse = dragInput.UserInputType == Enum.UserInputType.MouseButton1
		and input.UserInputType == Enum.UserInputType.MouseMovement
	if isMouse or input == dragInput then
		local delta = input.Position - dragStart
		main.Position = UDim2.new(
			startPosition.X.Scale, startPosition.X.Offset + delta.X,
			startPosition.Y.Scale, startPosition.Y.Offset + delta.Y
		)
	end
end)

local endConnection = UserInputService.InputEnded:Connect(function(input)
	if input == dragInput then
		dragInput = nil
	end
end)

-- ปิดหน้าต่าง = หยุดทำงานทั้งหมด
gui.Destroying:Connect(function()
	if idleConnection then
		idleConnection:Disconnect()
		idleConnection = nil
	end
	moveConnection:Disconnect()
	endConnection:Disconnect()
end)

setEnabled(START_ENABLED)
gui.Parent = guiParent
