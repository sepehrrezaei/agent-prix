# What the tests cover

This lists every row of the tables in the plan, and every design requirement, with the tests for it. "Open" means that no test can show it yet. `CoverageListTests` checks that each test named here exists.

The automatic tests use recordings of real agents, sample data and stand-ins for the services. **Nobody has used the finished app on a real Mac for a working day yet.**

## States, from the plan

| What happens | Tests | Open |
| --- | --- | --- |
| The agent works | `showsTheRightStates`, `everyStateLooksDifferent` | |
| It waits for your answer | `showsTheRightStates`, `notifiesOnlyWhenItMatters` | A Claude Code question on screen is not recorded. The test follows the documentation. Antigravity does not say that it waits for permission |
| It finishes a task | `showsTheRightStates`, `finishedParksAfterOneMinuteAndLeavesAfterFifteen`, `anAgentThatWaitedForItsHelpersFinishesWithTheLastOne`, `lastHelperCanStopJustBeforeTheParent`, `previousHelperDoesNotFinishBackgroundWork` | |
| The limit is reached | `aStoppedAgentWithAnEmptyLimitIsOutOfFuel`, `aWorkingAgentIsOutOfFuelOnlyOnceItGoesQuiet`, `emptyCarWithoutAProcessLeavesAfterTheConfiguredDelay`, `appearingDoesNotExtendAnEmptyParkedCarsStay` | No recording of a real empty limit |
| It is cancelled | `showsTheRightStates` | Antigravity sends nothing, so its car drives on until it is quiet for ten minutes |
| It crashes | `aKilledAgentLosesItsSignalParksAndLeaves` | |
| Several at once | `agentsAtTheSameTimeDoNotDisturbEachOther`, `twoAgentsInOneFolderStaySeparate` | |

## Apps, from the plan

| Service | Terminal | Desktop app | Editor |
| --- | --- | --- | --- |
| Claude Code | `showsTheRightStates` | Open: not recorded | Open: not recorded |
| Codex | `showsTheRightStates` | Open: not recorded | Open: not recorded |
| Antigravity | `showsTheRightStates` | Open: not recorded | Open: not recorded |

Recording these needs a person at the Mac. The gaps are listed in [recorded-events.md](recorded-events.md).

## Accounts, from the plan

| Account | Tests | Open |
| --- | --- | --- |
| One or more limits | `readsEveryLimit`, `readsEveryGroupAndLimit`, `readsBothLimits`, `showsTheFiveHourAndTheWeeklyLimitOnly` | Claude Code limits follow the documentation, not a recording |
| Extra credits | `readsEveryLimit`, `creditsKeepACarRunning`, `saysEveryKindOfAccount` | |
| Pay per use | `anAccountWithAKeyPaysPerUse`, `saysEveryKindOfAccount` | |
| Nothing reported yet | `aBrokenOrSlowCodexIsUnknown`, `aFailingAgyIsUnknown`, `unknownIsNotEmpty` | |
| Never used on this Mac | `codexHasNoRowOnlyWhenItWasNeverUsed`, `antigravityHasNoRowOnlyWhenItWasNeverUsed` | |
| Local model | `aLocalModelLeavesTheClaudeTankAlone`, `showsOllamaModelsAsLoadedUntilItStops`, `llamaCppDrivesWhileItIsBusy` | No real model server was used |

## Design requirements

| ID | Tests | Open |
| --- | --- | --- |
| R1 | `aClickOpensAndClosesThePanel`, `aClickOnTheIconClosesThePanelForGood`, `theIconReachesUpToTheEdgeOfTheScreen`, `drawsThePanel`, `lookingAlwaysEnds`, `anIdlePanelLooksFinished`, `aSecondCopySaysSo`, `theDemoEndsWhenThePanelCloses`, `aNotificationLeadsToTheRealRace`, `theDemoCanBeEndedWithTheKeys`, `drawsTheFirstPanel`, `thePanelIsCentredAndStaysOnItsScreen`, `thePanelStaysBelowTheIcon` | |
| R2 | `tellsAgentsInOneFolderApart`, `aClaudeCodeCarKeepsTheNameOfItsProject` | |
| R3 | `moreWorkIsFurtherAhead`, `firstNewsFromYesterdayCountsOnlyToday`, `aBubbleNeverCoversTheWords` | The last one only draws pictures. A person has to look at them |
| R4 | `waitingCarsStartAtTheTop`, `onlyACarThatStartsToWaitMoves`, `aCarThatLeftKeepsItsLaneUnderThePointer` | |
| R5 | `sixLanesShowAndTheRestWaits`, `aSmallScreenLimitsTheHeight` | |
| R6 | `countsHelpers`, `aLoadedHelperOnlyAnswersItsOwnQuestion`, `saysTheState` | |
| R7 | `drawsThePanel` | Only drawn |
| R8 | `saysTheState`, `drivingCarsOnScreenMatchThePictures` | |
| R9 | `showsTheRightStates`, `leavesNeedsYouAfterAnAnswer`, `saysTheState` | |
| R10 | `finishedParksAfterOneMinuteAndLeavesAfterFifteen` | |
| R11 | `timeOnTheTrackCanBeChanged` | |
| R12 | `outOfFuelNeedsALimitThatIsKnownToBeEmpty`, `outOfFuelFollowsTheGroupTheAgentUses`, `anUnrecognizedModelClearsOnlyItsOwnGroup`, `everyStateLooksDifferentWithoutColour` | |
| R13 | `aCrashedAgentShowsNoSignalAndThenParks`, `aSilentAgentThatStillRunsIsNotParked` | |
| R14 | `showsOllamaModelsAsLoadedUntilItStops` | |
| R15 | `aLimitThatIsNotReportedLeavesItsPlaceEmpty`, `twoAccountsGiveTwoTanks` | |
| R16 | `lowStartsBelow25Percent`, `theLowLevelCanBeChanged`, `showsTheRefuelTimeWhenLow`, `drawsThePanel` | The stripes are drawn in the pictures, but only looked at by hand |
| R17 | `showsTheRefuelTimeWhenLow` | |
| R18 | `aLimitWithoutANumberIsUnknownAndNotEmpty`, `aNumberFromBeforeTheRefuelIsUnknown`, `lowEmptyAndUnknownDifferWithoutColour` | |
| R19 | `saysEveryKindOfAccount` | |
| R20 | `saysEveryKindOfAccount` | |
| R21 | `showsTheLowestGroupThatStillHasFuel`, `aTankNamesEveryLimit`, `nonstandardLimitsHaveAReadableRow` | |
| R22 | `onlyOneIsOpenAndASecondClickClosesIt` | |
| R23 | `aCarTellsOnlyWhatIsKnown` | |
| R24 | `findsTheAppToOpen`, `opensTheAppOnlyWhenItIsKnown`, `aSharedProcessDoesNotNameTheHostApp` | Bringing a real app to the front. Codex agents that share one background process do not say in which app they are |
| R25 | `aTankNamesEveryLimit`, `aTankSaysHowOldItsNumbersAre` | |
| R26 | `neverPassesOnConversationText`, `questionTextDoesNotSurvive`, `namesTheProjectAndTheAppOnly` | |
| R27 | `theIconFollowsTheAgents`, `theVersionsDifferWithoutColour` | |
| R28 | `theDotStaysUntilTheUserAnswers` | |
| R29 | `oneQuestionNotifiesOnce`, `finishedIsOffUntilAskedFor`, `tellsEachLimitOnceUntilItRefuels`, `tellsEmptyAndThenRefuelledWhenTheTimeComes` | A real notification on a Mac |
| R30 | `drawsThePages` | Only drawn |
| R31 | `showsExactlyTheLinesItAdds`, `anAppWithoutItsHelperConnectsNothing`, `aRestoreWithoutOurHelperLeavesTheLinkAlone`, `nothingChangesBeforeTheUserAgrees`, `theNoteIsPrivateAndHoldsNothingOfTheUser`, `onlyThePasswordOpensTheBackup`, `opensItsOwnBackupAndLeavesNothing`, `refusesABackupWithoutAPassword`, `replacesAnOldBackupOnlyWhenTheUserAgreed`, `theOldBackupStaysIfTheNewOneFails`, `anEmptyBackupNeverReplacesAFullOne`, `neverReplacesTheBackupThatIsOpen`, `aFileIsReplacedOnlyWhenTheMacHasAsked`, `aNewBackupHasANameOfItsOwn`, `aBackupCannotLeadOutOfItself`, `saysWhenABackupIsFromElsewhere`, `aRestoredFileIsAsItWas`, `takesBackAFileThatWasNotThere`, `whatOthersAddedToANewFileStays`, `codexGoesBackToHowItWas`, `aFileThatWasNotThereCanBeTakenBackToo`, `bothFilesOfCodexGoBackInOneStep`, `aPartThatIsOutIsNeverCalledNothing`, `aPartCanBeOutBeforeItFails`, `saysWhatHappensToAFileThatWasNotThere`, `restoresOnlyToPlacesItKnows`, `aPlaceFromTheBackupIsNotTrusted`, `replacesOnlyWhatTheUserChose`, `replacesNothingWithoutTheNewBackup`, `saysWhyThereIsNothingToRestore`, `saysThatTheRestoreTakesTheConnectionOut`, `aFailedRestoreTakesNoConnectionOut`, `doesNotOfferToConnectAFileThatNobodyCanRead`, `connectAgainChoosesOnlyWhatWasLost`, `connectBesideAnAgentIsAboutThatAgent`, `connectAgainAlsoWorksInAWindowThatWasOpen`, `knowsWhatARestoreDoesToTheConnection`, `knowsWhenARestoreTakesTheApproval`, `oneThatCannotBeRestoredIsNamed`, `theLastPageComesAtOnce`, `saysWhenTheSavedFileMayBeDamaged`, `drawsTheRestore`, `theGuideHasEveryStepForEachFile`, `theGuideSaysWhatToDoWithANewFile`, `theBackupKeepsTheRealNames`, `theGuideLeadsBehindALink`, `theBackupIsAlwaysADiskImage`, `theBackupHasEveryFileThatRemovingChanges`, `theNextStartCleansUp`, `nothingIsConnectedWithoutTheBackup`, `theStepsByHandConnect`, `theCheckSaysWhatIsWrong`, `theCheckSeesABrokenStatusLine`, `allLinesWithoutTheHelperAreNotConnected`, `backNeverCallsABrokenOneConnected`, `saysWhatIsAddedAndWhere`, `saysWhenNothingIsConnected`, `aNewUserCanConnectFromThePanel`, `saysWhatIsConnectedAndWhatIsLeft`, `saysBothWhenOnlySomeAreConnected`, `finishingOpensThePanel`, `thePanelSaysWhenCodexWaitsForApproval`, `drawsTheOutcome`, `namesTheFileInALockedFolder`, `theWindowKeepsItsSize`, `afterRemovingThereIsNoReasonToPointAt`, `aRemarkIsNeverCalledDone`, `leadsBackToTheStepThatIsLeft`, `aConnectedAgentIsNeverMissing`, `theStepThatIsLeftIsOneClickAway` | |
| R32 | `removalGivesBackTheSameBytes`, `connectingKeepsEveryByte`, `laterChangesOfTheUserStay`, `removalKeepsTheStatusLineOfTheUser`, `removalTakesOutOnlyOurApprovals`, `theHookThatCodexNoLongerNeedsGoesToo`, `theApprovalsKeepEveryOtherByte`, `removesFromAFileItNoLongerFinds`, `aRemovalThatFailedCanBeTriedAgain`, `removalNeedsNoOldCopy`, `removesWhatWasAddedByHandElsewhere`, `removesEveryConnection`, `offersToRemoveOnlyWhatIsThere` | Real settings files |
| R33 | `voiceOverCanChooseTheLook`, `theUsualKeysWorkInATextField`, `settingsKnowsAtOnceWhatWasConnected`, `aSlowLookNeverBringsBackTheOldState`, `aSlowLookNeverUndoesWhatTheUserDid`, `theIconCanBeHiddenAndShownAgain`, `aChangeSurvivesARestart`, `openAtLoginFollowsTheMac`, `onlyADemoHidesOpenAtLogin`, `anotherLookTakesEffectAtOnce`, `dayAndNightCanBeFixed` | |
| R34 | `aConnectedAgentIsShownAgain`, `aHiddenServiceComesBackAsItWas`, `leavesOutHiddenServices`, `peopleCanChooseTheColourOfAService` | |
| R35 | `asksOnlyTheAgentsThatAreConnected`, `limitsOfAnAgentThatIsNotConnectedAreQuiet`, `contactsNothingBeforeAServerIsAdded`, `refusesOtherAddresses` | |
| R36 | `reduceMotionTakesEffectAtOnce`, `saysTheState` | That nothing moves while the panel is closed was measured by hand, see [processor-use.md](processor-use.md) |
| R37 | `everythingWorksWithTheKeysAlone`, `voiceOverReadsEverythingAndCanChoose`, `voiceOverCanChooseTheLook` | The rest of the Settings and welcome windows |
| R38 | `textHasEnoughContrast`, `everyStateLooksDifferent`, `carsDifferInShapeAlone`, `textHasEnoughContrastByDayAndByNight`, `everyStateLooksDifferentWithoutColour` | |
| R39 | `theCalmColoursAreThoseOfTheDesign`, `theFontIsThere` | The colours and sizes of the colourful look were compared with the mockups by hand |

## Pictures

The checks draw every screen in light and dark and keep the pictures with the run. The colourful panel was compared with its mockups by hand on 2026-12-27. The calm look is still open.
