#include "gtest/gtest.h"

#include "Dialogue_Control.h"

namespace
{
class NoEvent : public DialogueEvent
{
  public:
	bool Execute() override { return false; }
};
}

TEST(DialogueControl, aPausedQueueIsNotInFlight)
{
	EmptyDialogueQueue();
	EXPECT_FALSE(DialogueInFlight());

	DialogueEvent::Add(new NoEvent{});
	EXPECT_TRUE(DialogueInFlight());

	PauseDialogueQueue();
	EXPECT_FALSE(DialogueInFlight());
	EXPECT_FALSE(DialogueQueueIsEmpty()) << "the event waits, it is not lost";

	UnPauseDialogueQueue();
	EXPECT_TRUE(DialogueInFlight());

	EmptyDialogueQueue();
	EXPECT_FALSE(DialogueInFlight());
}
