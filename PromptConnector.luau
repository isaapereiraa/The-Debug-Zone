local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- PromptTriggeredEvent for interaction SFX
local function ensureEvt(name)
	if not ReplicatedStorage:FindFirstChild(name) then
		Instance.new("RemoteEvent", ReplicatedStorage).Name = name
	end
	return ReplicatedStorage[name]
end
local PromptTriggeredEvent = ensureEvt("PromptTriggeredEvent")

-- Esperar a que los managers estén disponibles
local World2Manager, World3Manager
for i = 1, 50 do
	World2Manager = require(game.ServerStorage:WaitForChild("World2Manager", 2))
	World3Manager = require(game.ServerStorage:WaitForChild("World3Manager", 2))
	if World2Manager and World3Manager then break end
	task.wait(0.1)
end

if not World2Manager or not World3Manager then
	warn("[PromptConnector] Managers no encontrados")
	return
end

-- -- CONECTAR MUNDO 2 ----------------------------------------------------------
local function connectMundo2()
	local mundo2 = workspace:FindFirstChild("Mundo2")
	if not mundo2 then
		warn("[PromptConnector] Mundo2 no encontrado")
		return
	end

	local terminals = {
		{ name = "Terminal1", action = "Reparar Código" },
		{ name = "Terminal2", action = "Verificar Diagnóstico" },
		{ name = "Terminal3", action = "Navegar Flujo" },
	}

	for _, t in ipairs(terminals) do
		local terminal = mundo2:FindFirstChild(t.name, true)
		if terminal then
			-- Buscar la parte raíz
			local root
			if terminal:IsA("Model") then
				root = terminal.PrimaryPart or terminal:FindFirstChildWhichIsA("BasePart")
			elseif terminal:IsA("BasePart") then
				root = terminal
			end

			if root then
				-- Eliminar prompts existentes
				for _, child in ipairs(root:GetDescendants()) do
					if child:IsA("ProximityPrompt") then child:Destroy() end
				end
				local existing = root:FindFirstChildOfClass("ProximityPrompt")
				if existing then existing:Destroy() end

				local pp = Instance.new("ProximityPrompt")
				pp.ActionText = t.action
				pp.ObjectText = t.name
				pp.KeyboardKeyCode = Enum.KeyCode.E
				pp.MaxActivationDistance = 10
				pp.HoldDuration = 0
				pp.RequiresLineOfSight = false
				pp.Parent = root

				pp.Triggered:Connect(function(player)
					PromptTriggeredEvent:FireClient(player)
					print("[PromptConnector] " .. player.Name .. " interactuó con " .. t.name)
					World2Manager.OnTerminalInteract(player, t.name)
				end)

				print("[PromptConnector] " .. t.name .. " conectado en " .. root.Name)
			else
				warn("[PromptConnector] " .. t.name .. " no tiene parte raíz")
			end
		else
			warn("[PromptConnector] Terminal no encontrado: " .. t.name)
		end
	end
end

-- -- CONECTAR MUNDO 3 ----------------------------------------------------------
local function connectMundo3()
	local mundo3 = workspace:FindFirstChild("Mundo3")
	if not mundo3 then
		warn("[PromptConnector] Mundo3 no encontrado")
		return
	end

	local fragments = {
		{ name = "FragmentoVirus1", action = "Analizar Código" },
		{ name = "FragmentoVirus2", action = "Verificar Diagnóstico" },
		{ name = "FragmentoVirus3", action = "Navegar Flujo" },
	}

	for _, f in ipairs(fragments) do
		local fragment = mundo3:FindFirstChild(f.name, true)
		if fragment then
			local root
			if fragment:IsA("Model") then
				root = fragment.PrimaryPart or fragment:FindFirstChildWhichIsA("BasePart")
			elseif fragment:IsA("BasePart") then
				root = fragment
			end

			if root then
				for _, child in ipairs(root:GetDescendants()) do
					if child:IsA("ProximityPrompt") then child:Destroy() end
				end
				local existing = root:FindFirstChildOfClass("ProximityPrompt")
				if existing then existing:Destroy() end

				local pp = Instance.new("ProximityPrompt")
				pp.ActionText = f.action
				pp.ObjectText = "Núcleo del Virus"
				pp.KeyboardKeyCode = Enum.KeyCode.E
				pp.MaxActivationDistance = 12
				pp.HoldDuration = 0.5
				pp.RequiresLineOfSight = false
				pp.Parent = root

				pp.Triggered:Connect(function(player)
					PromptTriggeredEvent:FireClient(player)
					print("[PromptConnector] " .. player.Name .. " interactuó con " .. f.name)
					World3Manager.OnFragmentInteract(player, f.name)
				end)

				print("[PromptConnector] " .. f.name .. " conectado en " .. root.Name)
			else
				warn("[PromptConnector] " .. f.name .. " no tiene parte raíz")
			end
		else
			warn("[PromptConnector] Fragmento no encontrado: " .. f.name)
		end
	end
end

-- Esperar a que el juego cargue
task.wait(3)
connectMundo2()
connectMundo3()
print("[PromptConnector] Todos los prompts conectados")
