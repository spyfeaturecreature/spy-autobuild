#include <Geode/Geode.hpp>
#include <Geode/loader/ModEvent.hpp>
#include <imgui-cocos.hpp>
#include <imgui.h>

#include <algorithm>
#include <set>
#include <sstream>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

using namespace geode::prelude;

namespace {
constexpr const char* TEMPLATE_KEY = "spy_featurecreature.autobuild/template";
constexpr const char* ACTIVATED_KEY = "spy_featurecreature.autobuild/activated";
constexpr const char* ACTIVATION_KEY = "free-broo-free-broo";

struct SerializedObject {
	std::vector<std::string> fields;
	int xIndex = -1;
	int yIndex = -1;
};

std::string g_template;
bool g_activated = false;
std::string g_keyInput;
std::string g_status = "Ready. Open a level editor and select objects.";
std::vector<SerializedObject> g_parsedTemplate;
bool g_windowVisible = true;

std::vector<std::string> splitString(std::string_view source, char separator) {
	std::vector<std::string> result;
	size_t start = 0;
	while (start <= source.size()) {
		size_t end = source.find(separator, start);
		if (end == std::string_view::npos) {
			result.emplace_back(source.substr(start));
			break;
		}
		result.emplace_back(source.substr(start, end - start));
		start = end + 1;
	}
	return result;
}

std::vector<SerializedObject> parseTemplate(std::string_view serialized) {
	std::vector<SerializedObject> objects;
	if (serialized.empty()) return objects;

	for (auto& objectData : splitString(serialized, ';')) {
		if (objectData.empty()) continue;

		SerializedObject object;
		object.fields = splitString(objectData, ',');
		for (size_t i = 0; i + 1 < object.fields.size(); i += 2) {
			if (object.fields[i] == "2") object.xIndex = static_cast<int>(i);
			if (object.fields[i] == "3") object.yIndex = static_cast<int>(i);
		}
		if (!object.fields.empty()) objects.push_back(std::move(object));
	}
	return objects;
}

void appendShiftedObject(std::string& output, const SerializedObject& object, float x, float y) {
	for (size_t i = 0; i + 1 < object.fields.size(); i += 2) {
		if (i > 0) output.push_back(',');

		output += object.fields[i];
		output.push_back(',');

		float number = 0.0f;
		bool shifted = false;
		try {
			number = std::stof(object.fields[i + 1]);
			if (static_cast<int>(i) == object.xIndex) {
				number += x;
				shifted = true;
			} else if (static_cast<int>(i) == object.yIndex) {
				number += y;
				shifted = true;
			}
		} catch (...) {
			shifted = false;
		}

		if (shifted) {
			output += fmt::format("{}", number);
		} else {
			output += object.fields[i + 1];
		}
	}
	output.push_back(';');
}

CCArray* getSelection(EditorUI* editor) {
	if (!editor) return nullptr;

	auto* selected = CCArray::create();
	if (!selected) return nullptr;

	std::set<CCObject*> seen;
	if (auto* many = editor->m_selectedObjects) {
		for (int i = 0; i < many->count(); ++i) {
			auto* object = many->objectAtIndex(i);
			if (object && seen.insert(object).second) selected->addObject(object);
		}
	}
	if (auto* one = editor->m_selectedObject) {
		if (seen.insert(one).second) selected->addObject(one);
	}

	return selected;
}

void saveSelection() {
	auto* editor = EditorUI::get();
	if (!editor) {
		g_status = "Open the level editor first.";
		return;
	}

	auto* selected = getSelection(editor);
	if (!selected || selected->count() == 0) {
		g_status = "Select the decoration objects you want, then press Set.";
		return;
	}

	g_template = editor->copyObjects(selected, true, false);
	g_parsedTemplate = parseTemplate(g_template);
	if (g_template.empty() || g_parsedTemplate.empty()) {
		g_status = "Couldn't save that selection.";
		return;
	}

	Mod::get()->setSavedValue(TEMPLATE_KEY, g_template);
	g_status = fmt::format("Saved {} selected object(s).", selected->count());
}

void applySelection() {
	auto* editor = EditorUI::get();
	if (!editor) {
		g_status = "Open the level editor first.";
		return;
	}
	if (g_template.empty()) {
		g_status = "No template yet. Select decoration and press Set first.";
		return;
	}

	auto* selected = getSelection(editor);
	if (!selected || selected->count() == 0) {
		g_status = "Select target objects in the level, then press Apply.";
		return;
	}

	std::string batch;
	std::set<std::pair<int, int>> seenPositions;
	int targetCount = 0;

	for (int i = 0; i < selected->count(); ++i) {
		auto* target = typeinfo_cast<GameObject*>(selected->objectAtIndex(i));
		if (!target) continue;

		CCPoint position = target->getPosition();
		auto positionKey = std::make_pair(
			static_cast<int>(position.x * 1000),
			static_cast<int>(position.y * 1000)
		);
		if (!seenPositions.insert(positionKey).second) continue;

		targetCount++;
		for (const auto& object : g_parsedTemplate) {
			appendShiftedObject(batch, object, position.x, position.y);
		}
	}

	if (targetCount == 0) {
		g_status = "No valid target positions were found.";
		return;
	}

	auto* placed = editor->pasteObjects(batch, true, false);
	int placedCount = placed ? placed->count() : 0;
	if (placedCount > 0) {
		g_status = fmt::format(
			"Placed {} object(s) at {} position(s). Undo once.",
			placedCount, targetCount
		);
	} else {
		g_status = "The editor didn't place any objects.";
	}
}

void activate() {
	if (g_keyInput != ACTIVATION_KEY) {
		g_status = "Incorrect key.";
		return;
	}

	g_activated = true;
	g_keyInput.clear();
	Mod::get()->setSavedValue(ACTIVATED_KEY, true);
	g_status = "Activated! Set and Apply are unlocked.";
}

void renderWindow() {
	if (!g_windowVisible) return;

	ImGui::SetNextWindowSize(ImVec2(440, 300), ImGuiCond_FirstUseEver);
	if (ImGui::Begin("Spy_FeatureCreature's Autobuild", &g_windowVisible,
		ImGuiWindowFlags_NoCollapse)) {
		ImGui::TextUnformatted("Spy_FeatureCreature's Autobuild");
		ImGui::TextUnformatted("Native Geode template-stamping prototype");
		ImGui::Separator();

		if (!g_activated) {
			char keyBuffer[65] = {};
			std::copy(g_keyInput.begin(), g_keyInput.end(), keyBuffer);
			if (ImGui::InputText("Activation key", keyBuffer, sizeof(keyBuffer))) {
				g_keyInput = keyBuffer;
			}
			if (ImGui::Button("Activate")) activate();
			ImGui::SameLine();
			if (ImGui::Button("Hint")) {
				g_status = fmt::format("Activation key: {}", ACTIVATION_KEY);
			}
		} else {
			if (ImGui::Button("Set")) saveSelection();
			ImGui::SameLine();
			if (ImGui::Button("Apply")) applySelection();
		}

		ImGui::TextWrapped("%s", g_status.c_str());
		ImGui::Separator();
		ImGui::TextUnformatted("Discord: spy_featurethecreature");
		ImGui::TextUnformatted("Roblox: Codigoerror10014");
	}
	ImGui::End();
}
}

$on_mod(Loaded) {
	g_template = Mod::get()->getSavedValue<std::string>(TEMPLATE_KEY, "");
	g_parsedTemplate = parseTemplate(g_template);
	g_activated = Mod::get()->getSavedValue<bool>(ACTIVATED_KEY, false);

	ImGuiCocos::get().setup([] {}).draw([] {
		renderWindow();
	});
}
