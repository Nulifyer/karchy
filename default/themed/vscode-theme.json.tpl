{
    "name": "Karchy",
    "$schema": "vscode://schemas/color-theme",
    "type": "{{ theme_type }}",
    "semanticHighlighting": true,
    "semanticTokenColors": {
        "parameter": "{{ foreground }}",
        "parameter.declaration": "{{ foreground }}",
        "variable": "{{ foreground }}",
        "variable.declaration": "{{ foreground }}",
        "variable.readonly": "{{ foreground }}",
        "variable.defaultLibrary": "{{ foreground }}",
        "variable.readonly.defaultLibrary:go": "{{ code_value }}",
        "property": "{{ foreground }}",
        "property.declaration": "{{ foreground }}",
        "property.readonly": "{{ foreground }}",
        "event": "{{ foreground }}",
        "tomlArrayKey": "{{ code_function }}",
        "tomlTableKey": "{{ code_function }}",
        "function": "{{ code_function }}",
        "function.declaration": "{{ code_function }}",
        "function.defaultLibrary": "{{ code_function }}",
        "method": "{{ code_function }}",
        "method.declaration": "{{ code_function }}",
        "class": "{{ code_type }}",
        "class.declaration": "{{ code_type }}",
        "class.defaultLibrary": "{{ code_type }}",
        "interface": "{{ code_type }}",
        "interface.declaration": "{{ code_type }}",
        "enum": "{{ code_type }}",
        "enumMember": "{{ code_value }}",
        "errorTag": "{{ code_value }}",
        "type": "{{ code_type }}",
        "type.declaration": "{{ code_type }}",
        "type.defaultLibrary": "{{ code_type }}",
        "typeParameter": "{{ code_type }}",
        "lifetime": "{{ code_type }}",
        "label": "{{ foreground }}",
        "delegate": "{{ code_type }}",
        "namespace": "{{ foreground }}",
        "macro": "{{ code_function }}",
        "decorator": "{{ code_function }}",
        "decorator:rust": "{{ code_function }}",
        "attribute": "{{ code_function }}",
        "keyword.attribute:rust": "{{ code_function }}",
        "string": "{{ code_string }}",
        "escapeSequence": "{{ code_operator }}",
        "formatSpecifier": "{{ code_operator }}",
        "stringEscapeCharacter": "{{ code_operator }}",
        "number": "{{ code_value }}",
        "boolean": "{{ code_value }}",
        "regexp": "{{ code_regex }}",
        "operator": "{{ code_operator }}",
        "operatorOverloaded": "{{ code_operator }}",
        "keyword": "{{ code_keyword }}",
        "comment": {"foreground": "{{ muted }}", "fontStyle": "italic"},
        "comment.documentation": {"foreground": "{{ muted }}", "fontStyle": "italic"}
    },
    "colors": {
        "foreground": "{{ foreground }}",
        "disabledForeground": "{{ dark_foreground }}",
        "focusBorder": "{{ accent }}80",
        "widget.shadow": "{{ background }}80",
        "selection.background": "{{ selection_background }}80",
        "descriptionForeground": "{{ muted }}",
        "errorForeground": "{{ red }}",
        "icon.foreground": "{{ foreground }}",
        "sash.hoverBorder": "{{ accent }}",

        "textBlockQuote.background": "{{ background }}",
        "textBlockQuote.border": "{{ accent }}",
        "textCodeBlock.background": "{{ background }}",
        "textLink.activeForeground": "{{ bright_blue }}",
        "textLink.foreground": "{{ blue }}",
        "textPreformat.foreground": "{{ foreground }}",
        "textPreformat.background": "{{ muted }}40",
        "textSeparator.foreground": "{{ muted }}",

        "toolbar.hoverBackground": "{{ muted }}60",
        "toolbar.activeBackground": "{{ muted }}",

        "button.background": "{{ accent }}",
        "button.foreground": "{{ background }}",
        "button.hoverBackground": "{{ blue }}",
        "button.secondaryForeground": "{{ foreground }}",
        "button.secondaryBackground": "{{ muted }}",
        "button.secondaryHoverBackground": "{{ muted }}80",
        "button.border": "{{ accent }}20",
        "checkbox.background": "{{ background }}",
        "checkbox.foreground": "{{ foreground }}",
        "checkbox.border": "{{ muted }}",
        "checkbox.selectBackground": "{{ accent }}",
        "checkbox.selectBorder": "{{ accent }}",

        "dropdown.background": "{{ background }}",
        "dropdown.listBackground": "{{ background }}",
        "dropdown.border": "{{ muted }}",
        "dropdown.foreground": "{{ foreground }}",

        "input.background": "{{ background }}",
        "input.border": "{{ muted }}",
        "input.foreground": "{{ foreground }}",
        "input.placeholderForeground": "{{ muted }}",
        "inputOption.activeBackground": "{{ accent }}40",
        "inputOption.activeBorder": "{{ accent }}",
        "inputOption.activeForeground": "{{ foreground }}",
        "inputOption.hoverBackground": "{{ muted }}",
        "inputValidation.errorBackground": "{{ red }}20",
        "inputValidation.errorForeground": "{{ red }}",
        "inputValidation.errorBorder": "{{ red }}",
        "inputValidation.infoBackground": "{{ blue }}20",
        "inputValidation.infoForeground": "{{ blue }}",
        "inputValidation.infoBorder": "{{ blue }}",
        "inputValidation.warningBackground": "{{ yellow }}20",
        "inputValidation.warningForeground": "{{ yellow }}",
        "inputValidation.warningBorder": "{{ yellow }}",

        "scrollbar.shadow": "{{ background }}",
        "scrollbarSlider.activeBackground": "{{ accent }}80",
        "scrollbarSlider.background": "{{ muted }}40",
        "scrollbarSlider.hoverBackground": "{{ muted }}80",

        "badge.background": "{{ accent }}",
        "badge.foreground": "{{ background }}",

        "progressBar.background": "{{ accent }}",

        "list.activeSelectionBackground": "{{ accent }}30",
        "list.activeSelectionForeground": "{{ foreground }}",
        "list.activeSelectionIconForeground": "{{ foreground }}",
        "list.dropBackground": "{{ accent }}20",
        "list.focusBackground": "{{ accent }}20",
        "list.focusForeground": "{{ foreground }}",
        "list.focusOutline": "{{ accent }}60",
        "list.highlightForeground": "{{ accent }}",
        "list.hoverBackground": "{{ accent }}20",
        "list.hoverForeground": "{{ foreground }}",
        "list.inactiveSelectionBackground": "{{ muted }}40",
        "list.inactiveSelectionForeground": "{{ foreground }}",
        "list.inactiveFocusBackground": "{{ muted }}40",
        "list.inactiveFocusOutline": "{{ muted }}",
        "list.invalidItemForeground": "{{ red }}",
        "list.errorForeground": "{{ red }}",
        "list.warningForeground": "{{ yellow }}",
        "listFilterWidget.background": "{{ background }}",
        "listFilterWidget.outline": "{{ accent }}",
        "listFilterWidget.noMatchesOutline": "{{ red }}",
        "list.filterMatchBackground": "{{ accent }}30",
        "list.filterMatchBorder": "{{ accent }}",
        "tree.indentGuidesStroke": "{{ muted }}",
        "tree.inactiveIndentGuidesStroke": "{{ muted }}60",
        "tree.tableColumnsBorder": "{{ muted }}",
        "tree.tableOddRowsBackground": "{{ muted }}20",

        "activityBar.background": "{{ background }}",
        "activityBar.dropBorder": "{{ accent }}",
        "activityBar.foreground": "{{ foreground }}",
        "activityBar.inactiveForeground": "{{ muted }}",
        "activityBar.border": "{{ background }}",
        "activityBarBadge.background": "{{ accent }}",
        "activityBarBadge.foreground": "{{ background }}",
        "activityBar.activeBorder": "{{ accent }}",
        "activityBar.activeBackground": "{{ muted }}80",

        "sideBar.background": "{{ background }}",
        "sideBar.foreground": "{{ foreground }}",
        "sideBar.border": "{{ background }}",
        "sideBar.dropBackground": "{{ accent }}20",
        "sideBarTitle.foreground": "{{ foreground }}",
        "sideBarSectionHeader.background": "{{ background }}",
        "sideBarSectionHeader.foreground": "{{ foreground }}",
        "sideBarSectionHeader.border": "{{ muted }}40",

        "minimap.findMatchHighlight": "{{ accent }}80",
        "minimap.selectionHighlight": "{{ accent }}60",
        "minimap.errorHighlight": "{{ red }}",
        "minimap.warningHighlight": "{{ yellow }}",
        "minimap.background": "{{ background }}",
        "minimap.selectionOccurrenceHighlight": "{{ accent }}40",
        "minimap.foregroundOpacity": "{{ background }}c0",
        "minimapSlider.background": "{{ muted }}20",
        "minimapSlider.hoverBackground": "{{ muted }}40",
        "minimapSlider.activeBackground": "{{ muted }}60",
        "minimapGutter.addedBackground": "{{ green }}",
        "minimapGutter.modifiedBackground": "{{ orange }}",
        "minimapGutter.deletedBackground": "{{ red }}",

        "editorGroup.border": "{{ muted }}40",
        "editorGroup.dropBackground": "{{ accent }}20",
        "editorGroup.dropIntoPromptForeground": "{{ foreground }}",
        "editorGroup.dropIntoPromptBackground": "{{ background }}",
        "editorGroup.dropIntoPromptBorder": "{{ accent }}",
        "editorGroupHeader.noTabsBackground": "{{ background }}",
        "editorGroupHeader.tabsBackground": "{{ background }}",
        "editorGroupHeader.tabsBorder": "{{ background }}",
        "editorGroupHeader.border": "{{ background }}",
        "editorGroup.emptyBackground": "{{ background }}",
        "tab.activeBackground": "{{ background }}",
        "tab.unfocusedActiveBackground": "{{ background }}",
        "tab.activeForeground": "{{ foreground }}",
        "tab.activeBorder": "{{ accent }}",
        "tab.activeBorderTop": "{{ accent }}",
        "tab.unfocusedActiveBorder": "{{ muted }}",
        "tab.unfocusedActiveBorderTop": "{{ muted }}",
        "tab.border": "{{ background }}",
        "tab.inactiveBackground": "{{ background }}",
        "tab.inactiveForeground": "{{ muted }}",
        "tab.unfocusedActiveForeground": "{{ foreground }}",
        "tab.unfocusedInactiveForeground": "{{ muted }}",
        "tab.hoverBackground": "{{ muted }}40",
        "tab.unfocusedHoverBackground": "{{ muted }}40",
        "tab.hoverForeground": "{{ foreground }}",
        "tab.hoverBorder": "{{ accent }}40",
        "tab.activeModifiedBorder": "{{ yellow }}",
        "tab.inactiveModifiedBorder": "{{ yellow }}80",
        "tab.unfocusedActiveModifiedBorder": "{{ yellow }}80",
        "tab.unfocusedInactiveModifiedBorder": "{{ yellow }}60",
        "tab.lastPinnedBorder": "{{ muted }}",
        "editorPane.background": "{{ background }}",

        "editor.background": "{{ background }}",
        "editor.foreground": "{{ foreground }}",
        "editorLineNumber.foreground": "{{ muted }}",
        "editorLineNumber.activeForeground": "{{ foreground }}",
        "editorLineNumber.dimmedForeground": "{{ muted }}80",
        "editorCursor.background": "{{ background }}",
        "editorCursor.foreground": "{{ bright_foreground }}",
        "editor.selectionBackground": "{{ selection_background }}60",
        "editor.selectionForeground": "{{ selection_foreground }}",
        "editor.inactiveSelectionBackground": "{{ selection_background }}30",
        "editor.selectionHighlightBackground": "{{ accent }}20",
        "editor.selectionHighlightBorder": "{{ accent }}40",
        "editor.wordHighlightBackground": "{{ accent }}20",
        "editor.wordHighlightBorder": "{{ accent }}40",
        "editor.wordHighlightStrongBackground": "{{ accent }}30",
        "editor.wordHighlightStrongBorder": "{{ accent }}60",
        "editor.wordHighlightTextBackground": "{{ accent }}15",
        "editor.wordHighlightTextBorder": "{{ accent }}30",
        "editor.findMatchBackground": "{{ yellow }}40",
        "editor.findMatchBorder": "{{ yellow }}",
        "editor.findMatchHighlightBackground": "{{ yellow }}25",
        "editor.findMatchHighlightBorder": "{{ yellow }}60",
        "editor.findRangeHighlightBackground": "{{ accent }}15",
        "editor.findRangeHighlightBorder": "{{ accent }}30",
        "searchEditor.findMatchBackground": "{{ yellow }}40",
        "searchEditor.findMatchBorder": "{{ yellow }}",
        "editor.hoverHighlightBackground": "{{ accent }}20",
        "editor.lineHighlightBackground": "{{ mix background foreground 6% }}",
        "editor.lineHighlightBorder": "{{ mix background foreground 30% }}",
        "editorLink.activeForeground": "{{ blue }}",
        "editor.rangeHighlightBackground": "{{ accent }}10",
        "editor.rangeHighlightBorder": "{{ accent }}20",
        "editor.symbolHighlightBackground": "{{ accent }}20",
        "editor.symbolHighlightBorder": "{{ accent }}40",
        "editorWhitespace.foreground": "{{ muted }}60",
        "editorIndentGuide.background1": "{{ muted }}30",
        "editorIndentGuide.background2": "{{ muted }}30",
        "editorIndentGuide.background3": "{{ muted }}30",
        "editorIndentGuide.background4": "{{ muted }}30",
        "editorIndentGuide.background5": "{{ muted }}30",
        "editorIndentGuide.background6": "{{ muted }}30",
        "editorIndentGuide.activeBackground1": "{{ muted }}80",
        "editorIndentGuide.activeBackground2": "{{ muted }}80",
        "editorIndentGuide.activeBackground3": "{{ muted }}80",
        "editorIndentGuide.activeBackground4": "{{ muted }}80",
        "editorIndentGuide.activeBackground5": "{{ muted }}80",
        "editorIndentGuide.activeBackground6": "{{ muted }}80",
        "editorInlayHint.background": "{{ muted }}30",
        "editorInlayHint.foreground": "{{ muted }}",
        "editorInlayHint.typeBackground": "{{ yellow }}15",
        "editorInlayHint.typeForeground": "{{ yellow }}",
        "editorInlayHint.parameterBackground": "{{ bright_magenta }}15",
        "editorInlayHint.parameterForeground": "{{ bright_magenta }}",
        "editorRuler.foreground": "{{ muted }}40",
        "editorCodeLens.foreground": "{{ muted }}",
        "editorLightBulb.foreground": "{{ yellow }}",
        "editorLightBulbAutoFix.foreground": "{{ green }}",
        "editorLightBulbAi.foreground": "{{ magenta }}",
        "editorBracketMatch.background": "{{ accent }}30",
        "editorBracketMatch.border": "{{ accent }}",
        "editorBracketHighlight.foreground1": "{{ blue }}",
        "editorBracketHighlight.foreground2": "{{ yellow }}",
        "editorBracketHighlight.foreground3": "{{ green }}",
        "editorBracketHighlight.foreground4": "{{ cyan }}",
        "editorBracketHighlight.foreground5": "{{ magenta }}",
        "editorBracketHighlight.foreground6": "{{ orange }}",
        "editorBracketHighlight.unexpectedBracket.foreground": "{{ red }}",
        "editorBracketPairGuide.activeBackground1": "{{ blue }}60",
        "editorBracketPairGuide.activeBackground2": "{{ yellow }}60",
        "editorBracketPairGuide.activeBackground3": "{{ green }}60",
        "editorBracketPairGuide.activeBackground4": "{{ cyan }}60",
        "editorBracketPairGuide.activeBackground5": "{{ magenta }}60",
        "editorBracketPairGuide.activeBackground6": "{{ orange }}60",
        "editorBracketPairGuide.background1": "{{ blue }}30",
        "editorBracketPairGuide.background2": "{{ yellow }}30",
        "editorBracketPairGuide.background3": "{{ green }}30",
        "editorBracketPairGuide.background4": "{{ cyan }}30",
        "editorBracketPairGuide.background5": "{{ magenta }}30",
        "editorBracketPairGuide.background6": "{{ orange }}30",
        "editorOverviewRuler.background": "{{ background }}",
        "editorOverviewRuler.border": "{{ muted }}20",
        "editorOverviewRuler.findMatchForeground": "{{ yellow }}80",
        "editorOverviewRuler.rangeHighlightForeground": "{{ accent }}60",
        "editorOverviewRuler.selectionHighlightForeground": "{{ accent }}80",
        "editorOverviewRuler.wordHighlightForeground": "{{ accent }}60",
        "editorOverviewRuler.wordHighlightStrongForeground": "{{ accent }}80",
        "editorOverviewRuler.wordHighlightTextForeground": "{{ accent }}40",
        "editorOverviewRuler.modifiedForeground": "{{ orange }}80",
        "editorOverviewRuler.addedForeground": "{{ green }}80",
        "editorOverviewRuler.deletedForeground": "{{ red }}80",
        "editorOverviewRuler.errorForeground": "{{ red }}",
        "editorOverviewRuler.warningForeground": "{{ yellow }}",
        "editorOverviewRuler.infoForeground": "{{ blue }}",
        "editorOverviewRuler.bracketMatchForeground": "{{ accent }}",
        "editorError.foreground": "{{ red }}",
        "editorError.background": "{{ red }}15",
        "editorError.border": "{{ red }}00",
        "editorWarning.foreground": "{{ yellow }}",
        "editorWarning.background": "{{ yellow }}15",
        "editorWarning.border": "{{ yellow }}00",
        "editorInfo.foreground": "{{ blue }}",
        "editorInfo.background": "{{ blue }}15",
        "editorInfo.border": "{{ blue }}00",
        "editorHint.foreground": "{{ cyan }}",
        "editorHint.border": "{{ cyan }}00",
        "problemsErrorIcon.foreground": "{{ red }}",
        "problemsWarningIcon.foreground": "{{ yellow }}",
        "problemsInfoIcon.foreground": "{{ blue }}",
        "editorUnnecessaryCode.opacity": "{{ background }}80",
        "editorUnnecessaryCode.border": "{{ muted }}",
        "editorGutter.background": "{{ background }}",
        "editorGutter.modifiedBackground": "{{ orange }}",
        "editorGutter.addedBackground": "{{ green }}",
        "editorGutter.deletedBackground": "{{ red }}",
        "editorGutter.commentRangeForeground": "{{ muted }}",
        "editorGutter.commentGlyphForeground": "{{ accent }}",
        "editorGutter.commentUnresolvedGlyphForeground": "{{ yellow }}",
        "editorGutter.foldingControlForeground": "{{ muted }}",
        "editorCommentsWidget.resolvedBorder": "{{ green }}",
        "editorCommentsWidget.unresolvedBorder": "{{ yellow }}",
        "editorCommentsWidget.rangeBackground": "{{ accent }}10",
        "editorCommentsWidget.rangeActiveBackground": "{{ accent }}20",

        "diffEditor.insertedTextBackground": "{{ green }}20",
        "diffEditor.insertedTextBorder": "{{ green }}00",
        "diffEditor.removedTextBackground": "{{ red }}20",
        "diffEditor.removedTextBorder": "{{ red }}00",
        "diffEditor.insertedLineBackground": "{{ green }}15",
        "diffEditor.removedLineBackground": "{{ red }}15",
        "diffEditorGutter.insertedLineBackground": "{{ green }}30",
        "diffEditorGutter.removedLineBackground": "{{ red }}30",
        "diffEditorOverview.insertedForeground": "{{ green }}80",
        "diffEditorOverview.removedForeground": "{{ red }}80",
        "diffEditor.diagonalFill": "{{ muted }}30",
        "diffEditor.unchangedRegionBackground": "{{ background }}",
        "diffEditor.unchangedRegionForeground": "{{ muted }}",
        "diffEditor.unchangedCodeBackground": "{{ background }}40",
        "diffEditor.move.border": "{{ cyan }}80",
        "diffEditor.moveActive.border": "{{ cyan }}",

        "editorWidget.foreground": "{{ foreground }}",
        "editorWidget.background": "{{ background }}",
        "editorWidget.border": "{{ muted }}",
        "editorWidget.resizeBorder": "{{ accent }}",
        "editorSuggestWidget.background": "{{ background }}",
        "editorSuggestWidget.border": "{{ muted }}",
        "editorSuggestWidget.foreground": "{{ foreground }}",
        "editorSuggestWidget.focusHighlightForeground": "{{ accent }}",
        "editorSuggestWidget.highlightForeground": "{{ accent }}",
        "editorSuggestWidget.selectedBackground": "{{ accent }}30",
        "editorSuggestWidget.selectedForeground": "{{ foreground }}",
        "editorSuggestWidget.selectedIconForeground": "{{ foreground }}",
        "editorSuggestWidgetStatus.foreground": "{{ muted }}",
        "editorHoverWidget.foreground": "{{ foreground }}",
        "editorHoverWidget.background": "{{ background }}",
        "editorHoverWidget.border": "{{ muted }}",
        "editorHoverWidget.highlightForeground": "{{ accent }}",
        "editorHoverWidget.statusBarBackground": "{{ muted }}30",
        "editorGhostText.foreground": "{{ muted }}",
        "editorGhostText.background": "{{ muted }}10",
        "editorGhostText.border": "{{ muted }}00",
        "editorStickyScroll.background": "{{ background }}",
        "editorStickyScrollHover.background": "{{ muted }}40",
        "debugExceptionWidget.background": "{{ red }}20",
        "debugExceptionWidget.border": "{{ red }}",
        "editorMarkerNavigation.background": "{{ background }}",
        "editorMarkerNavigationError.background": "{{ red }}20",
        "editorMarkerNavigationError.headerBackground": "{{ red }}15",
        "editorMarkerNavigationWarning.background": "{{ yellow }}20",
        "editorMarkerNavigationWarning.headerBackground": "{{ yellow }}15",
        "editorMarkerNavigationInfo.background": "{{ blue }}20",
        "editorMarkerNavigationInfo.headerBackground": "{{ blue }}15",

        "peekView.border": "{{ accent }}",
        "peekViewEditor.background": "{{ background }}",
        "peekViewEditorGutter.background": "{{ background }}",
        "peekViewEditor.matchHighlightBackground": "{{ yellow }}30",
        "peekViewEditor.matchHighlightBorder": "{{ yellow }}",
        "peekViewResult.background": "{{ background }}",
        "peekViewResult.fileForeground": "{{ foreground }}",
        "peekViewResult.lineForeground": "{{ muted }}",
        "peekViewResult.matchHighlightBackground": "{{ yellow }}30",
        "peekViewResult.selectionBackground": "{{ accent }}30",
        "peekViewResult.selectionForeground": "{{ foreground }}",
        "peekViewTitle.background": "{{ background }}",
        "peekViewTitleDescription.foreground": "{{ muted }}",
        "peekViewTitleLabel.foreground": "{{ foreground }}",

        "merge.currentContentBackground": "{{ cyan }}20",
        "merge.currentHeaderBackground": "{{ cyan }}40",
        "merge.incomingContentBackground": "{{ green }}20",
        "merge.incomingHeaderBackground": "{{ green }}40",
        "merge.commonContentBackground": "{{ muted }}20",
        "merge.commonHeaderBackground": "{{ muted }}40",
        "merge.border": "{{ muted }}",
        "editorOverviewRuler.currentContentForeground": "{{ cyan }}",
        "editorOverviewRuler.incomingContentForeground": "{{ green }}",
        "editorOverviewRuler.commonContentForeground": "{{ muted }}",
        "mergeEditor.change.background": "{{ accent }}15",
        "mergeEditor.change.word.background": "{{ accent }}30",
        "mergeEditor.conflict.handledUnfocused.border": "{{ green }}80",
        "mergeEditor.conflict.handled.minimapOverViewRuler": "{{ green }}",
        "mergeEditor.conflict.unhandledUnfocused.border": "{{ yellow }}80",
        "mergeEditor.conflict.unhandled.minimapOverViewRuler": "{{ yellow }}",
        "mergeEditor.conflictingLines.background": "{{ yellow }}15",
        "mergeEditor.changeBase.background": "{{ muted }}20",
        "mergeEditor.changeBase.word.background": "{{ muted }}40",

        "panel.background": "{{ background }}",
        "panel.border": "{{ muted }}40",
        "panel.dropBorder": "{{ accent }}",
        "panelTitle.activeBorder": "{{ accent }}",
        "panelTitle.activeForeground": "{{ foreground }}",
        "panelTitle.inactiveForeground": "{{ muted }}",
        "panelInput.border": "{{ muted }}",
        "panelSection.border": "{{ muted }}40",
        "panelSection.dropBackground": "{{ accent }}20",
        "panelSectionHeader.background": "{{ background }}",
        "panelSectionHeader.foreground": "{{ foreground }}",
        "panelSectionHeader.border": "{{ muted }}40",

        "outputView.background": "{{ background }}",
        "outputViewStickyScroll.background": "{{ background }}",

        "statusBar.background": "{{ background }}",
        "statusBar.foreground": "{{ foreground }}",
        "statusBar.border": "{{ background }}",
        "statusBar.debuggingBackground": "{{ yellow }}",
        "statusBar.debuggingForeground": "{{ background }}",
        "statusBar.debuggingBorder": "{{ yellow }}",
        "statusBar.noFolderBackground": "{{ background }}",
        "statusBar.noFolderForeground": "{{ foreground }}",
        "statusBar.noFolderBorder": "{{ background }}",
        "statusBar.focusBorder": "{{ accent }}",
        "statusBarItem.activeBackground": "{{ muted }}",
        "statusBarItem.hoverBackground": "{{ muted }}60",
        "statusBarItem.hoverForeground": "{{ foreground }}",
        "statusBarItem.prominentForeground": "{{ background }}",
        "statusBarItem.prominentBackground": "{{ accent }}",
        "statusBarItem.prominentHoverBackground": "{{ accent }}80",
        "statusBarItem.prominentHoverForeground": "{{ background }}",
        "statusBarItem.remoteBackground": "{{ accent }}",
        "statusBarItem.remoteForeground": "{{ background }}",
        "statusBarItem.remoteHoverBackground": "{{ accent }}80",
        "statusBarItem.remoteHoverForeground": "{{ background }}",
        "statusBarItem.errorBackground": "{{ red }}",
        "statusBarItem.errorForeground": "{{ background }}",
        "statusBarItem.errorHoverBackground": "{{ red }}80",
        "statusBarItem.errorHoverForeground": "{{ background }}",
        "statusBarItem.warningBackground": "{{ yellow }}",
        "statusBarItem.warningForeground": "{{ background }}",
        "statusBarItem.warningHoverBackground": "{{ yellow }}80",
        "statusBarItem.warningHoverForeground": "{{ background }}",
        "statusBarItem.compactHoverBackground": "{{ muted }}",
        "statusBarItem.focusBorder": "{{ accent }}",

        "titleBar.activeBackground": "{{ background }}",
        "titleBar.activeForeground": "{{ foreground }}",
        "titleBar.inactiveBackground": "{{ background }}",
        "titleBar.inactiveForeground": "{{ muted }}",
        "titleBar.border": "{{ background }}",

        "menubar.selectionForeground": "{{ foreground }}",
        "menubar.selectionBackground": "{{ accent }}30",
        "menubar.selectionBorder": "{{ accent }}00",
        "menu.foreground": "{{ foreground }}",
        "menu.background": "{{ background }}",
        "menu.selectionForeground": "{{ foreground }}",
        "menu.selectionBackground": "{{ accent }}30",
        "menu.selectionBorder": "{{ accent }}00",
        "menu.separatorBackground": "{{ muted }}",
        "menu.border": "{{ muted }}",

        "commandCenter.foreground": "{{ foreground }}",
        "commandCenter.activeForeground": "{{ foreground }}",
        "commandCenter.background": "{{ background }}",
        "commandCenter.activeBackground": "{{ muted }}",
        "commandCenter.border": "{{ muted }}",
        "commandCenter.inactiveForeground": "{{ muted }}",
        "commandCenter.inactiveBorder": "{{ muted }}",
        "commandCenter.activeBorder": "{{ accent }}",
        "commandCenter.debuggingBackground": "{{ yellow }}20",

        "notificationCenter.border": "{{ muted }}",
        "notificationCenterHeader.foreground": "{{ foreground }}",
        "notificationCenterHeader.background": "{{ background }}",
        "notificationToast.border": "{{ muted }}",
        "notifications.foreground": "{{ foreground }}",
        "notifications.background": "{{ background }}",
        "notifications.border": "{{ muted }}",
        "notificationLink.foreground": "{{ accent }}",
        "notificationsErrorIcon.foreground": "{{ red }}",
        "notificationsWarningIcon.foreground": "{{ yellow }}",
        "notificationsInfoIcon.foreground": "{{ blue }}",

        "banner.background": "{{ accent }}20",
        "banner.foreground": "{{ foreground }}",
        "banner.iconForeground": "{{ accent }}",

        "extensionButton.prominentBackground": "{{ accent }}",
        "extensionButton.prominentForeground": "{{ background }}",
        "extensionButton.prominentHoverBackground": "{{ accent }}80",
        "extensionButton.background": "{{ muted }}",
        "extensionButton.foreground": "{{ foreground }}",
        "extensionButton.hoverBackground": "{{ muted }}80",
        "extensionButton.separator": "{{ background }}",
        "extensionBadge.remoteBackground": "{{ accent }}",
        "extensionBadge.remoteForeground": "{{ background }}",
        "extensionIcon.starForeground": "{{ yellow }}",
        "extensionIcon.verifiedForeground": "{{ cyan }}",
        "extensionIcon.preReleaseForeground": "{{ yellow }}",
        "extensionIcon.sponsorForeground": "{{ magenta }}",

        "pickerGroup.border": "{{ muted }}",
        "pickerGroup.foreground": "{{ accent }}",
        "quickInput.background": "{{ background }}",
        "quickInput.foreground": "{{ foreground }}",
        "quickInputList.focusBackground": "{{ accent }}30",
        "quickInputList.focusForeground": "{{ foreground }}",
        "quickInputList.focusIconForeground": "{{ foreground }}",
        "quickInputTitle.background": "{{ background }}",

        "keybindingLabel.background": "{{ muted }}40",
        "keybindingLabel.foreground": "{{ foreground }}",
        "keybindingLabel.border": "{{ muted }}",
        "keybindingLabel.bottomBorder": "{{ muted }}",
        "keybindingTable.headerBackground": "{{ background }}",
        "keybindingTable.rowsBackground": "{{ muted }}20",

        "terminal.background": "{{ background }}",
        "terminal.foreground": "{{ foreground }}",
        "terminal.border": "{{ muted }}40",
        "terminal.selectionBackground": "{{ selection_background }}60",
        "terminal.selectionForeground": "{{ selection_foreground }}",
        "terminal.inactiveSelectionBackground": "{{ selection_background }}30",
        "terminal.findMatchBackground": "{{ yellow }}40",
        "terminal.findMatchBorder": "{{ yellow }}",
        "terminal.findMatchHighlightBackground": "{{ yellow }}25",
        "terminal.findMatchHighlightBorder": "{{ yellow }}60",
        "terminal.hoverHighlightBackground": "{{ accent }}20",
        "terminalCursor.background": "{{ background }}",
        "terminalCursor.foreground": "{{ bright_foreground }}",
        "terminal.ansiBlack": "{{ background }}",
        "terminal.ansiRed": "{{ red }}",
        "terminal.ansiGreen": "{{ green }}",
        "terminal.ansiYellow": "{{ yellow }}",
        "terminal.ansiBlue": "{{ blue }}",
        "terminal.ansiMagenta": "{{ magenta }}",
        "terminal.ansiCyan": "{{ cyan }}",
        "terminal.ansiWhite": "{{ foreground }}",
        "terminal.ansiBrightBlack": "{{ muted }}",
        "terminal.ansiBrightRed": "{{ bright_red }}",
        "terminal.ansiBrightGreen": "{{ bright_green }}",
        "terminal.ansiBrightYellow": "{{ bright_yellow }}",
        "terminal.ansiBrightBlue": "{{ bright_blue }}",
        "terminal.ansiBrightMagenta": "{{ bright_magenta }}",
        "terminal.ansiBrightCyan": "{{ bright_cyan }}",
        "terminal.ansiBrightWhite": "{{ bright_foreground }}",
        "terminal.tab.activeBorder": "{{ accent }}",
        "terminalCommandDecoration.defaultBackground": "{{ muted }}",
        "terminalCommandDecoration.successBackground": "{{ green }}",
        "terminalCommandDecoration.errorBackground": "{{ red }}",
        "terminalOverviewRuler.cursorForeground": "{{ bright_foreground }}",
        "terminalOverviewRuler.findMatchForeground": "{{ yellow }}",
        "terminalStickyScroll.background": "{{ background }}",
        "terminalStickyScrollHover.background": "{{ muted }}40",

        "debugToolBar.background": "{{ background }}",
        "debugToolBar.border": "{{ muted }}",
        "debugView.stateLabelForeground": "{{ foreground }}",
        "debugView.stateLabelBackground": "{{ accent }}30",
        "debugView.valueChangedHighlight": "{{ cyan }}40",
        "debugView.exceptionLabelForeground": "{{ background }}",
        "debugView.exceptionLabelBackground": "{{ red }}",
        "debugTokenExpression.name": "{{ magenta }}",
        "debugTokenExpression.value": "{{ foreground }}",
        "debugTokenExpression.string": "{{ green }}",
        "debugTokenExpression.boolean": "{{ orange }}",
        "debugTokenExpression.number": "{{ orange }}",
        "debugTokenExpression.error": "{{ red }}",

        "testing.iconFailed": "{{ red }}",
        "testing.iconErrored": "{{ red }}",
        "testing.iconPassed": "{{ green }}",
        "testing.runAction": "{{ green }}",
        "testing.iconQueued": "{{ yellow }}",
        "testing.iconUnset": "{{ muted }}",
        "testing.iconSkipped": "{{ yellow }}",
        "testing.peekBorder": "{{ accent }}",
        "testing.peekHeaderBackground": "{{ background }}",
        "testing.message.error.decorationForeground": "{{ red }}",
        "testing.message.error.lineBackground": "{{ red }}15",
        "testing.message.info.decorationForeground": "{{ blue }}",
        "testing.message.info.lineBackground": "{{ blue }}15",

        "welcomePage.background": "{{ background }}",
        "welcomePage.tileBackground": "{{ background }}",
        "welcomePage.tileHoverBackground": "{{ muted }}40",
        "welcomePage.tileBorder": "{{ muted }}",
        "welcomePage.progress.background": "{{ muted }}",
        "welcomePage.progress.foreground": "{{ accent }}",
        "walkThrough.embeddedEditorBackground": "{{ background }}",
        "walkthrough.stepTitle.foreground": "{{ foreground }}",

        "gitDecoration.addedResourceForeground": "{{ green }}",
        "gitDecoration.modifiedResourceForeground": "{{ orange }}",
        "gitDecoration.deletedResourceForeground": "{{ red }}",
        "gitDecoration.renamedResourceForeground": "{{ cyan }}",
        "gitDecoration.stageModifiedResourceForeground": "{{ orange }}",
        "gitDecoration.stageDeletedResourceForeground": "{{ red }}",
        "gitDecoration.untrackedResourceForeground": "{{ green }}",
        "gitDecoration.ignoredResourceForeground": "{{ muted }}",
        "gitDecoration.conflictingResourceForeground": "{{ yellow }}",
        "gitDecoration.submoduleResourceForeground": "{{ magenta }}",

        "settings.headerForeground": "{{ foreground }}",
        "settings.modifiedItemIndicator": "{{ accent }}",
        "settings.dropdownBackground": "{{ background }}",
        "settings.dropdownForeground": "{{ foreground }}",
        "settings.dropdownBorder": "{{ muted }}",
        "settings.dropdownListBorder": "{{ muted }}",
        "settings.checkboxBackground": "{{ background }}",
        "settings.checkboxForeground": "{{ foreground }}",
        "settings.checkboxBorder": "{{ muted }}",
        "settings.rowHoverBackground": "{{ muted }}60",
        "settings.textInputBackground": "{{ background }}",
        "settings.textInputForeground": "{{ foreground }}",
        "settings.textInputBorder": "{{ muted }}",
        "settings.numberInputBackground": "{{ background }}",
        "settings.numberInputForeground": "{{ foreground }}",
        "settings.numberInputBorder": "{{ muted }}",
        "settings.focusedRowBackground": "{{ accent }}10",
        "settings.focusedRowBorder": "{{ accent }}40",
        "settings.headerBorder": "{{ muted }}",
        "settings.sashBorder": "{{ muted }}",
        "settings.settingsHeaderHoverForeground": "{{ accent }}",

        "breadcrumb.foreground": "{{ muted }}",
        "breadcrumb.background": "{{ background }}",
        "breadcrumb.focusForeground": "{{ foreground }}",
        "breadcrumb.activeSelectionForeground": "{{ foreground }}",
        "breadcrumbPicker.background": "{{ background }}",

        "editor.snippetTabstopHighlightBackground": "{{ accent }}20",
        "editor.snippetTabstopHighlightBorder": "{{ accent }}40",
        "editor.snippetFinalTabstopHighlightBackground": "{{ green }}20",
        "editor.snippetFinalTabstopHighlightBorder": "{{ green }}40",

        "symbolIcon.arrayForeground": "{{ orange }}",
        "symbolIcon.booleanForeground": "{{ orange }}",
        "symbolIcon.classForeground": "{{ yellow }}",
        "symbolIcon.colorForeground": "{{ cyan }}",
        "symbolIcon.constantForeground": "{{ bright_yellow }}",
        "symbolIcon.constructorForeground": "{{ blue }}",
        "symbolIcon.enumeratorForeground": "{{ yellow }}",
        "symbolIcon.enumeratorMemberForeground": "{{ orange }}",
        "symbolIcon.eventForeground": "{{ yellow }}",
        "symbolIcon.fieldForeground": "{{ foreground }}",
        "symbolIcon.fileForeground": "{{ foreground }}",
        "symbolIcon.folderForeground": "{{ foreground }}",
        "symbolIcon.functionForeground": "{{ blue }}",
        "symbolIcon.interfaceForeground": "{{ yellow }}",
        "symbolIcon.keyForeground": "{{ bright_magenta }}",
        "symbolIcon.keywordForeground": "{{ bright_magenta }}",
        "symbolIcon.methodForeground": "{{ blue }}",
        "symbolIcon.moduleForeground": "{{ yellow }}",
        "symbolIcon.namespaceForeground": "{{ blue }}",
        "symbolIcon.nullForeground": "{{ orange }}",
        "symbolIcon.numberForeground": "{{ orange }}",
        "symbolIcon.objectForeground": "{{ yellow }}",
        "symbolIcon.operatorForeground": "{{ bright_blue }}",
        "symbolIcon.packageForeground": "{{ yellow }}",
        "symbolIcon.propertyForeground": "{{ foreground }}",
        "symbolIcon.referenceForeground": "{{ bright_magenta }}",
        "symbolIcon.snippetForeground": "{{ green }}",
        "symbolIcon.stringForeground": "{{ green }}",
        "symbolIcon.structForeground": "{{ yellow }}",
        "symbolIcon.textForeground": "{{ foreground }}",
        "symbolIcon.typeParameterForeground": "{{ yellow }}",
        "symbolIcon.unitForeground": "{{ orange }}",
        "symbolIcon.variableForeground": "{{ bright_magenta }}",

        "debugIcon.breakpointForeground": "{{ red }}",
        "debugIcon.breakpointDisabledForeground": "{{ muted }}",
        "debugIcon.breakpointUnverifiedForeground": "{{ yellow }}",
        "debugIcon.breakpointCurrentStackframeForeground": "{{ yellow }}",
        "debugIcon.breakpointStackframeForeground": "{{ green }}",
        "debugIcon.startForeground": "{{ green }}",
        "debugIcon.pauseForeground": "{{ yellow }}",
        "debugIcon.stopForeground": "{{ red }}",
        "debugIcon.disconnectForeground": "{{ red }}",
        "debugIcon.restartForeground": "{{ green }}",
        "debugIcon.stepOverForeground": "{{ blue }}",
        "debugIcon.stepIntoForeground": "{{ cyan }}",
        "debugIcon.stepOutForeground": "{{ magenta }}",
        "debugIcon.continueForeground": "{{ green }}",
        "debugIcon.stepBackForeground": "{{ yellow }}",
        "debugConsole.infoForeground": "{{ blue }}",
        "debugConsole.warningForeground": "{{ yellow }}",
        "debugConsole.errorForeground": "{{ red }}",
        "debugConsole.sourceForeground": "{{ foreground }}",
        "debugConsoleInputIcon.foreground": "{{ accent }}",

        "notebook.editorBackground": "{{ background }}",
        "notebook.cellBorderColor": "{{ muted }}40",
        "notebook.cellHoverBackground": "{{ muted }}40",
        "notebook.cellInsertionIndicator": "{{ accent }}",
        "notebook.cellStatusBarItemHoverBackground": "{{ muted }}",
        "notebook.cellToolbarSeparator": "{{ muted }}",
        "notebook.cellEditorBackground": "{{ background }}",
        "notebook.focusedCellBackground": "{{ muted }}80",
        "notebook.focusedCellBorder": "{{ accent }}",
        "notebook.focusedEditorBorder": "{{ accent }}",
        "notebook.inactiveFocusedCellBorder": "{{ muted }}",
        "notebook.inactiveSelectedCellBorder": "{{ muted }}",
        "notebook.outputContainerBackgroundColor": "{{ background }}",
        "notebook.outputContainerBorderColor": "{{ muted }}40",
        "notebook.selectedCellBackground": "{{ accent }}15",
        "notebook.selectedCellBorder": "{{ accent }}40",
        "notebook.symbolHighlightBackground": "{{ accent }}20",
        "notebookStatusErrorIcon.foreground": "{{ red }}",
        "notebookStatusRunningIcon.foreground": "{{ accent }}",
        "notebookStatusSuccessIcon.foreground": "{{ green }}",
        "notebookEditorOverviewRuler.runningCellForeground": "{{ accent }}",

        "charts.foreground": "{{ foreground }}",
        "charts.lines": "{{ muted }}",
        "charts.red": "{{ red }}",
        "charts.blue": "{{ blue }}",
        "charts.yellow": "{{ yellow }}",
        "charts.orange": "{{ orange }}",
        "charts.green": "{{ green }}",
        "charts.purple": "{{ magenta }}",

        "ports.iconRunningProcessForeground": "{{ accent }}",

        "commentsView.resolvedIcon": "{{ green }}",
        "commentsView.unresolvedIcon": "{{ yellow }}",

        "editorWatermark.foreground": "{{ muted }}",

        "inlineChat.background": "{{ background }}",
        "inlineChat.border": "{{ muted }}",
        "inlineChat.shadow": "{{ background }}80",
        "inlineChatInput.border": "{{ muted }}",
        "inlineChatInput.focusBorder": "{{ accent }}",
        "inlineChatInput.placeholderForeground": "{{ muted }}",
        "inlineChatInput.background": "{{ background }}",
        "inlineChatDiff.inserted": "{{ green }}20",
        "inlineChatDiff.removed": "{{ red }}20",

        "chat.requestBackground": "{{ background }}",
        "chat.requestBorder": "{{ muted }}"
    },
    "tokenColors": [
        {
            "name": "Comment",
            "scope": ["comment", "punctuation.definition.comment"],
            "settings": {
                "fontStyle": "italic",
                "foreground": "{{ muted }}"
            }
        },
        {
            "name": "Variable",
            "scope": ["variable", "string constant.other.placeholder", "support.type.metaclass.python", "entity.name.variable.preprocessor.symbol.cs", "support.type.object.module", "support.type.custom-property", "entity.name.class.lua", "meta.embedded.lua"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        },
        {
            "name": "Variable Parameter",
            "scope": ["variable.parameter", "entity.name.variable.parameter", "meta.function.parameter", "meta.function.parameter variable.other.php", "meta.function.parameter punctuation.definition.variable.php", "meta.parameters entity.name.function", "variable.language.self.lua"],
            "settings": {
                "foreground": "{{ foreground }}",
                "fontStyle": "italic"
            }
        },
        {
            "name": "Variable Property",
            "scope": ["variable.other.property", "variable.other.object.property", "variable.other.member", "entity.name.variable.field", "entity.name.variable.property", "entity.name.variable.event", "variable.other.class.php", "variable.object.property", "variable.other.constant.property", "support.variable.property", "entity.other.attribute.lua"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        },
        {
            "name": "Variable Constant",
            "scope": ["variable.other.constant", "source.php support.constant"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        },
        {
            "name": "Enum Member",
            "scope": ["variable.other.enummember", "entity.name.variable.enum-member", "constant.character.enum.graphql", "support.type.location.graphql", "entity.name.error.zig"],
            "settings": {
                "foreground": "{{ code_value }}"
            }
        },
        {
            "name": "Invalid",
            "scope": ["invalid", "invalid.illegal"],
            "settings": {
                "foreground": "{{ red }}",
                "fontStyle": "strikethrough"
            }
        },
        {
            "name": "Invalid Deprecated",
            "scope": ["invalid.deprecated"],
            "settings": {
                "foreground": "{{ red }}",
                "fontStyle": "strikethrough"
            }
        },
        {
            "name": "Keyword",
            "scope": ["keyword", "storage.type", "storage.modifier", "storage.type.built-in.primitive", "storage.type.class", "storage.type.function", "support.function.construct", "variable.other.value.cs", "variable.language.discard.cs", "storage.type.alias.shell"],
            "settings": {
                "foreground": "{{ code_keyword }}"
            }
        },
        {
            "name": "Keyword Control",
            "scope": ["keyword.control", "keyword.control.flow"],
            "settings": {
                "foreground": "{{ code_keyword }}"
            }
        },
        {
            "name": "Keyword Operator",
            "scope": ["keyword.operator", "keyword.operator.logical", "keyword.operator.comparison", "storage.type.function.arrow", "constant.language.import-export-all", "punctuation.or.graphql"],
            "settings": {
                "foreground": "{{ code_operator }}"
            }
        },
        {
            "name": "Keyword Operator Word",
            "scope": ["keyword.operator.new", "keyword.operator.expression", "keyword.operator.type.asserts", "keyword.operator.logical.and.media.css", "keyword.operator.logical.not.media.css", "keyword.operator.logical.only.media.css", "keyword.operator.logical.feature", "keyword.operator.logical.scss", "keyword.operator.logic.media.less", "keyword.operator.logical.python", "keyword.operator.sizeof", "keyword.operator.wordlike keyword.operator", "keyword.operator.functionlike keyword.operator", "keyword.operator.as.php", "keyword.operator.type.php", "keyword.operator.logical.lua"],
            "settings": {
                "foreground": "{{ code_keyword }}"
            }
        },
        {
            "name": "Operator",
            "scope": ["punctuation.accessor", "punctuation.separator.question-mark.cs", "punctuation.separator.dot-access", "punctuation.separator.pointer-access", "punctuation.separator.inheritance.php", "punctuation.definition.arrow.php", "keyword.definition.arrow.php", "storage.modifier.pointer", "storage.modifier.reference", "entity.name.operator", "punctuation.separator.scope-resolution"],
            "settings": {
                "foreground": "{{ code_operator }}"
            }
        },
        {
            "name": "Type",
            "scope": ["entity.name.type", "support.type", "storage.type.built-in"],
            "settings": {
                "foreground": "{{ code_type }}"
            }
        },
        {
            "name": "Type Builtin",
            "scope": ["storage.type.primitive", "support.type.primitive", "support.type.builtin"],
            "settings": {
                "foreground": "{{ code_keyword }}"
            }
        },
        {
            "name": "Type Builtin Name",
            "scope": ["support.type.python", "support.type.exception.python", "storage.type.numeric.go", "storage.type.string.go", "storage.type.error.go", "storage.type.byte.go", "storage.type.boolean.go", "storage.type.rune.go", "storage.type.uintptr.go", "storage.type.numeric.rust", "storage.type.primitive.rust", "support.type.primitive.odin", "keyword.type.integer.zig", "keyword.type.c.zig"],
            "settings": {
                "foreground": "{{ code_type }}"
            }
        },
        {
            "name": "Type Class",
            "scope": ["entity.name.type.class", "support.class", "entity.other.inherited-class", "support.attribute"],
            "settings": {
                "foreground": "{{ code_type }}"
            }
        },
        {
            "name": "Type Interface",
            "scope": ["entity.name.type.interface"],
            "settings": {
                "foreground": "{{ code_type }}"
            }
        },
        {
            "name": "Type Enum",
            "scope": ["entity.name.type.enum"],
            "settings": {
                "foreground": "{{ code_type }}"
            }
        },
        {
            "name": "Type Parameter",
            "scope": ["entity.name.type.parameter"],
            "settings": {
                "foreground": "{{ code_type }}",
                "fontStyle": "italic"
            }
        },
        {
            "name": "Namespace",
            "scope": ["entity.name.namespace", "entity.name.type.module", "entity.name.type.namespace", "support.other.namespace", "entity.name.module", "storage.modifier.import", "storage.modifier.package"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        },
        {
            "name": "Function",
            "scope": ["entity.name.function", "meta.function-call.generic", "support.function"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "Function Builtin",
            "scope": ["support.function.builtin", "support.function.library", "support.function.std.rust", "support.function.kernel.ruby", "support.function.lua", "support.function.zig"],
            "settings": {
                "foreground": "{{ code_function }}",
                "fontStyle": "bold"
            }
        },
        {
            "name": "Function Method",
            "scope": ["entity.name.function.method", "meta.method.declaration"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "Function Decorator",
            "scope": ["entity.name.function.decorator", "meta.decorator", "punctuation.decorator", "meta.decorator variable.other.readwrite", "punctuation.definition.decorator.python", "meta.function.decorator.python support.type.python"],
            "settings": {
                "foreground": "{{ code_function }}",
                "fontStyle": "italic"
            }
        },
        {
            "name": "Punctuation",
            "scope": ["punctuation", "meta.brace", "meta.bracket", "keyword.operator.return-value.php", "storage.modifier.array.bracket", "source.lua", "source.zig", "punctuation.section.embedded.begin.lua", "punctuation.section.embedded.end.lua", "punctuation.separator.key-value.zig", "keyword.operator.type.annotation.odin", "punctuation.separator.key-value.html", "meta.tag.xml", "meta.tag.preprocessor.xml"],
            "settings": {
                "foreground": "{{ dark_foreground }}"
            }
        },
        {
            "name": "Punctuation Type Annotation",
            "scope": ["keyword.operator.type.annotation", "keyword.operator.optional", "keyword.operator.definiteassignment", "keyword.operator.type.modifier", "keyword.operator.nulltype.graphql", "meta.tag.attributes keyword.operator.assignment"],
            "settings": {
                "foreground": "{{ dark_foreground }}"
            }
        },
        {
            "name": "Constant Numeric",
            "scope": ["constant.numeric", "constant.numeric.integer", "constant.numeric.float", "constant.numeric.hex", "constant.numeric.octal", "constant.numeric.binary", "keyword.other.unit", "storage.type.numeric.bigint"],
            "settings": {
                "foreground": "{{ code_value }}"
            }
        },
        {
            "name": "Number Affix",
            "scope": ["storage.type.number.python", "storage.type.imaginary.number.python", "keyword.other.unit.hexadecimal.go", "keyword.other.unit.octal.go", "keyword.other.unit.binary.go", "keyword.other.unit.imaginary.go", "keyword.other.unit.exponent.decimal.go", "keyword.other.unit.exponent.hexadecimal.go", "constant.numeric storage.type.numeric.rust", "punctuation.separator.dot.decimal.rust"],
            "settings": {
                "foreground": "{{ code_value }}"
            }
        },
        {
            "name": "Constant Boolean",
            "scope": ["constant.language.boolean"],
            "settings": {
                "foreground": "{{ code_value }}"
            }
        },
        {
            "name": "Constant Builtin",
            "scope": ["constant.language", "constant.language.null", "constant.language.undefined"],
            "settings": {
                "foreground": "{{ code_value }}"
            }
        },
        {
            "name": "C# Keyword Literal",
            "scope": ["source.cs constant.language", "source.cs constant.language.boolean", "source.cs constant.language.null"],
            "settings": {
                "foreground": "{{ code_keyword }}"
            }
        },
        {
            "name": "Constant Builtin Name",
            "scope": ["constant.language.nan", "constant.language.infinity"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        },
        {
            "name": "Constant Character",
            "scope": ["constant.character"],
            "settings": {
                "foreground": "{{ code_string }}"
            }
        },
        {
            "name": "Constant Character Escape",
            "scope": ["constant.character.escape", "constant.character.entity", "constant.character.entity punctuation.definition.entity", "constant.character.entity punctuation.definition.constant"],
            "settings": {
                "foreground": "{{ code_operator }}"
            }
        },
        {
            "name": "String",
            "scope": ["string", "string.quoted", "string.template", "punctuation.definition.string", "punctuation.definition.char"],
            "settings": {
                "foreground": "{{ code_string }}"
            }
        },
        {
            "name": "String Quote",
            "scope": ["punctuation.definition.string.begin.python", "punctuation.definition.string.end.python", "punctuation.definition.string.begin.go", "punctuation.definition.string.end.go", "punctuation.definition.string.rust", "punctuation.definition.string.raw.rust", "punctuation.definition.char.rust"],
            "settings": {
                "foreground": "{{ code_string }}"
            }
        },
        {
            "name": "String Prefix",
            "scope": ["storage.type.string.python"],
            "settings": {
                "foreground": "{{ code_string }}"
            }
        },
        {
            "name": "String Format",
            "scope": ["storage.type.format.python", "constant.other.placeholder.go", "punctuation.definition.interpolation.rust"],
            "settings": {
                "foreground": "{{ code_operator }}"
            }
        },
        {
            "name": "Go Rune",
            "scope": ["string.quoted.rune.go", "string.quoted.rune.go punctuation.definition.string.begin.go", "string.quoted.rune.go punctuation.definition.string.end.go", "constant.other.rune.go"],
            "settings": {
                "foreground": "{{ code_value }}"
            }
        },
        {
            "name": "String Interpolation",
            "scope": ["punctuation.definition.template-expression", "punctuation.section.embedded", "meta.embedded.line"],
            "settings": {
                "foreground": "{{ code_operator }}"
            }
        },
        {
            "name": "String Regexp",
            "scope": ["string.regexp", "constant.character.escape.regexp", "storage.modifier.flag.regexp"],
            "settings": {
                "foreground": "{{ code_regex }}"
            }
        },
        {
            "name": "Regexp Class",
            "scope": ["constant.other.character-class.regexp", "constant.character.character-class.regexp", "constant.other.character-class.set.regexp", "constant.character.set.regexp"],
            "settings": {
                "foreground": "{{ code_keyword }}"
            }
        },
        {
            "name": "Regexp Anchor",
            "scope": ["keyword.control.anchor.regexp", "keyword.operator.or.regexp"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "Regexp Group",
            "scope": ["punctuation.definition.group.regexp", "punctuation.definition.group.assertion.regexp", "punctuation.definition.character-class.regexp", "support.other.parenthesis.regexp"],
            "settings": {
                "foreground": "{{ code_string }}"
            }
        },
        {
            "name": "Support",
            "scope": ["support.type.property-name", "support.type.map.key"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "Support Constant",
            "scope": ["support.constant"],
            "settings": {
                "foreground": "{{ code_value }}"
            }
        },
        {
            "name": "Tag",
            "scope": ["entity.name.tag"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "Tag Attribute",
            "scope": ["entity.other.attribute-name"],
            "settings": {
                "foreground": "{{ code_operator }}"
            }
        },
        {
            "name": "Tag Namespace",
            "scope": ["entity.name.tag.namespace", "entity.other.attribute-name.namespace"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        },
        {
            "name": "Markup Doctype",
            "scope": ["meta.tag.metadata.doctype.html entity.name.tag.html"],
            "settings": {
                "foreground": "{{ code_keyword }}"
            }
        },
        {
            "name": "Markup Doctype Name",
            "scope": ["meta.tag.metadata.doctype.html entity.other.attribute-name.html"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        },
        {
            "name": "CSS Property",
            "scope": ["support.type.property-name.css", "support.type.vendored.property-name.css", "meta.property-name.css"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "CSS Value",
            "scope": ["support.constant.property-value.css", "meta.property-value.css"],
            "settings": {
                "foreground": "{{ code_string }}"
            }
        },
        {
            "name": "CSS Selector",
            "scope": ["entity.other.attribute-name.class", "entity.other.attribute-name.id", "entity.other.attribute-name.placeholder"],
            "settings": {
                "foreground": "{{ code_operator }}"
            }
        },
        {
            "name": "CSS Pseudo",
            "scope": ["entity.other.attribute-name.pseudo-class", "entity.other.attribute-name.pseudo-element"],
            "settings": {
                "foreground": "{{ code_operator }}",
                "fontStyle": "italic"
            }
        },
        {
            "name": "CSS Units",
            "scope": ["keyword.other.unit.css"],
            "settings": {
                "foreground": "{{ code_value }}"
            }
        },
        {
            "name": "JSON Key Level 0",
            "scope": ["source.json meta.structure.dictionary.json support.type.property-name.json"],
            "settings": {
                "foreground": "{{ orange }}"
            }
        },
        {
            "name": "JSON Key Level 1",
            "scope": ["source.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json support.type.property-name.json"],
            "settings": {
                "foreground": "{{ yellow }}"
            }
        },
        {
            "name": "JSON Key Level 2",
            "scope": ["source.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json support.type.property-name.json"],
            "settings": {
                "foreground": "{{ blue }}"
            }
        },
        {
            "name": "JSON Key Level 3",
            "scope": ["source.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json support.type.property-name.json"],
            "settings": {
                "foreground": "{{ bright_magenta }}"
            }
        },
        {
            "name": "JSON Key Level 4",
            "scope": ["source.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json support.type.property-name.json"],
            "settings": {
                "foreground": "{{ cyan }}"
            }
        },
        {
            "name": "JSON Key Level 5+",
            "scope": ["source.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json meta.structure.dictionary.value.json meta.structure.dictionary.json support.type.property-name.json"],
            "settings": {
                "foreground": "{{ green }}"
            }
        },
        {
            "name": "Markdown Heading",
            "scope": ["markup.heading", "entity.name.section.markdown", "punctuation.definition.heading.markdown"],
            "settings": {
                "foreground": "{{ code_function }}",
                "fontStyle": "bold"
            }
        },
        {
            "name": "Markdown Bold",
            "scope": ["markup.bold", "punctuation.definition.bold.markdown"],
            "settings": {
                "foreground": "{{ foreground }}",
                "fontStyle": "bold"
            }
        },
        {
            "name": "Markdown Italic",
            "scope": ["markup.italic", "punctuation.definition.italic.markdown"],
            "settings": {
                "foreground": "{{ foreground }}",
                "fontStyle": "italic"
            }
        },
        {
            "name": "Markdown Link",
            "scope": ["markup.underline.link", "string.other.link.title.markdown", "string.other.link.description.markdown"],
            "settings": {
                "foreground": "{{ blue }}"
            }
        },
        {
            "name": "Markdown Code",
            "scope": ["markup.inline.raw", "markup.fenced_code.block", "markup.raw.block"],
            "settings": {
                "foreground": "{{ code_string }}"
            }
        },
        {
            "name": "Markdown Quote",
            "scope": ["markup.quote", "punctuation.definition.quote.begin.markdown"],
            "settings": {
                "foreground": "{{ muted }}",
                "fontStyle": "italic"
            }
        },
        {
            "name": "Markdown List",
            "scope": ["punctuation.definition.list.begin.markdown"],
            "settings": {
                "foreground": "{{ code_operator }}"
            }
        },
        {
            "name": "Diff Inserted",
            "scope": ["markup.inserted", "punctuation.definition.inserted"],
            "settings": {
                "foreground": "{{ green }}"
            }
        },
        {
            "name": "Diff Deleted",
            "scope": ["markup.deleted", "punctuation.definition.deleted"],
            "settings": {
                "foreground": "{{ red }}"
            }
        },
        {
            "name": "Diff Changed",
            "scope": ["markup.changed", "punctuation.definition.changed"],
            "settings": {
                "foreground": "{{ orange }}"
            }
        },
        {
            "name": "This/Self",
            "scope": ["variable.language.this", "variable.language.self", "variable.language.base", "variable.language.super", "variable.language.this.php punctuation.definition.variable.php"],
            "settings": {
                "foreground": "{{ code_keyword }}",
                "fontStyle": "italic"
            }
        },
        {
            "name": "Object Keys",
            "scope": ["meta.object-literal.key", "string.unquoted.alias.graphql", "string.unquoted.graphql", "constant.object.key.graphql"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "Label",
            "scope": ["string.unquoted.label.js", "entity.name.label", "string.tag.lua"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        },
        {
            "name": "Rust Lifetime",
            "scope": ["entity.name.type.lifetime.rust", "punctuation.definition.lifetime.rust"],
            "settings": {
                "foreground": "{{ code_type }}",
                "fontStyle": "italic"
            }
        },
        {
            "name": "Rust Macro",
            "scope": ["entity.name.function.macro.rust", "support.function.macro.rust"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "Rust Keyword",
            "scope": ["storage.type.rust", "entity.name.function.macro.rules.rust"],
            "settings": {
                "foreground": "{{ code_keyword }}"
            }
        },
        {
            "name": "Rust Attribute",
            "scope": ["meta.attribute.rust", "meta.attribute.rust entity.name.type.rust"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "Rust Enum Variant",
            "scope": ["entity.name.type.option.rust", "entity.name.type.result.rust"],
            "settings": {
                "foreground": "{{ code_value }}"
            }
        },
        {
            "name": "Rust Parameter",
            "scope": ["meta.function.definition.rust variable.other.rust"],
            "settings": {
                "foreground": "{{ foreground }}",
                "fontStyle": "italic"
            }
        },
        {
            "name": "Rust Separator",
            "scope": ["keyword.operator.key-value.rust"],
            "settings": {
                "foreground": "{{ dark_foreground }}"
            }
        },
        {
            "name": "Shell Variable",
            "scope": ["variable.other.normal.shell", "variable.other.positional.shell", "variable.other.bracket.shell", "variable.language.special.shell"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        },
        {
            "name": "Shell Command",
            "scope": ["entity.name.command.shell"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "Shell Builtin",
            "scope": ["support.function.builtin.shell"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "Shell Operator",
            "scope": ["punctuation.separator.statement.and.shell", "punctuation.separator.statement.or.shell"],
            "settings": {
                "foreground": "{{ code_operator }}"
            }
        },
        {
            "name": "YAML Key",
            "scope": ["entity.name.tag.yaml"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "YAML Constant",
            "scope": ["constant.language.boolean.yaml", "constant.language.null.yaml"],
            "settings": {
                "foreground": "{{ code_value }}"
            }
        },
        {
            "name": "YAML Anchor",
            "scope": ["entity.name.type.anchor.yaml", "variable.other.anchor.yaml", "variable.other.alias.yaml"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        },
        {
            "name": "YAML Tag",
            "scope": ["storage.type.tag-handle.yaml", "storage.type.tag.yaml", "storage.type.tag.shorthand.yaml", "storage.type.tag.verbatim.yaml", "storage.type.tag.non-specific.yaml"],
            "settings": {
                "foreground": "{{ code_type }}"
            }
        },
        {
            "name": "YAML Block Scalar",
            "scope": ["keyword.control.flow.block-scalar.literal.yaml", "keyword.control.flow.block-scalar.folded.yaml", "storage.modifier.chomping-indicator.yaml"],
            "settings": {
                "foreground": "{{ dark_foreground }}"
            }
        },
        {
            "name": "TOML Key",
            "scope": ["keyword.key.toml", "support.type.property-name.toml"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "TOML Table",
            "scope": ["entity.other.attribute-name.table.toml", "support.type.property-name.table.toml", "support.type.property-name.array.toml"],
            "settings": {
                "foreground": "{{ code_function }}",
                "fontStyle": "bold"
            }
        },
        {
            "name": "TOML Constant",
            "scope": ["constant.language.boolean.toml", "constant.other.time.date.toml", "constant.other.time.time.toml", "constant.other.time.datetime.local.toml", "constant.other.time.datetime.offset.toml"],
            "settings": {
                "foreground": "{{ code_value }}"
            }
        },
        {
            "name": "INI Section",
            "scope": ["entity.name.section.group-title.ini"],
            "settings": {
                "foreground": "{{ code_function }}",
                "fontStyle": "bold"
            }
        },
        {
            "name": "INI Key",
            "scope": ["keyword.other.definition.ini"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "Make Target",
            "scope": ["entity.name.function.target.makefile"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "Make Variable",
            "scope": ["variable.other.makefile", "variable.language.makefile"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        },
        {
            "name": "Make Operator",
            "scope": ["punctuation.separator.key-value.makefile"],
            "settings": {
                "foreground": "{{ code_operator }}"
            }
        },
        {
            "name": "Make Target Separator",
            "scope": ["meta.scope.target.makefile punctuation.separator.key-value.makefile"],
            "settings": {
                "foreground": "{{ dark_foreground }}"
            }
        },
        {
            "name": "Go Package",
            "scope": ["entity.name.package.go", "entity.name.type.package.go", "variable.other.import.go", "entity.name.import.go"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        },
        {
            "name": "Java Type",
            "scope": ["storage.type.java", "storage.type.generic.java", "storage.type.object.array.java"],
            "settings": {
                "foreground": "{{ code_type }}"
            }
        },
        {
            "name": "Java Package",
            "scope": ["storage.modifier.import.java", "storage.modifier.package.java"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        },
        {
            "name": "Python Self",
            "scope": ["variable.parameter.function.language.special.self.python", "variable.parameter.function.language.special.cls.python", "variable.language.special.self.python", "variable.language.special.cls.python"],
            "settings": {
                "foreground": "{{ foreground }}",
                "fontStyle": "italic"
            }
        },
        {
            "name": "Python Magic",
            "scope": ["support.function.magic.python"],
            "settings": {
                "foreground": "{{ code_function }}",
                "fontStyle": "italic"
            }
        },
        {
            "name": "Python Magic Variable",
            "scope": ["support.variable.magic.python"],
            "settings": {
                "foreground": "{{ foreground }}",
                "fontStyle": "italic"
            }
        },
        {
            "name": "PHP Variable",
            "scope": ["variable.other.php", "punctuation.definition.variable.php"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        },
        {
            "name": "C Preprocessor",
            "scope": ["meta.preprocessor.c", "meta.preprocessor.include.c", "keyword.control.directive", "keyword.control.directive punctuation.definition.directive", "entity.name.function.preprocessor", "entity.name.other.preprocessor"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "Odin Directive",
            "scope": ["entity.name.tag.odin", "keyword.other.odin", "keyword.control.attribute.odin", "entity.other.attribute-name.odin"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "C# Preprocessor",
            "scope": ["meta.preprocessor.cs", "meta.preprocessor.cs keyword.preprocessor", "meta.preprocessor.cs punctuation.separator.hash"],
            "settings": {
                "foreground": "{{ code_function }}"
            }
        },
        {
            "name": "Doc Comment",
            "scope": ["comment.block.documentation.cs entity.name.tag", "comment.block.documentation.cs entity.other.attribute-name", "comment.block.documentation.cs punctuation", "comment.block.documentation.cs punctuation.definition.tag", "comment.block.documentation.cs punctuation.separator.equals", "comment.block.documentation.cs punctuation.definition.string", "comment.block.documentation.cs string.quoted", "comment.block.documentation.phpdoc.php keyword"],
            "settings": {
                "foreground": "{{ muted }}",
                "fontStyle": "italic"
            }
        },
        {
            "name": "SQL Keyword",
            "scope": ["keyword.other.DML.sql", "keyword.other.DDL.sql"],
            "settings": {
                "foreground": "{{ code_keyword }}"
            }
        },
        {
            "name": "GraphQL Type",
            "scope": ["support.type.graphql", "entity.name.type.graphql", "support.type.builtin.graphql", "entity.scalar.graphql"],
            "settings": {
                "foreground": "{{ code_type }}"
            }
        },
        {
            "name": "GraphQL Field",
            "scope": ["variable.graphql", "variable.other.graphql", "variable.arguments.graphql"],
            "settings": {
                "foreground": "{{ foreground }}"
            }
        }
    ]
}
