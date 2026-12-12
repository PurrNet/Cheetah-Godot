using System.Text;
using Godot;

namespace PurrNet.Simulation
{
    /// <summary>Snapshot of a layer's current or next state on a <see cref="PurrAnimator"/> (<c>Animator.StateInfo</c>).</summary>
    public struct AnimatorStateInfo
    {
        public int fullPathHash { get; }
        public int nameHash => fullPathHash;
        public int shortNameHash { get; }
        public float normalizedTime { get; }
        public float length { get; }
        public float speed { get; }
        public float speedMultiplier { get; }
        public int tagHash { get; }
        public bool loop { get; }

        public bool IsName(string name)
        {
            int h = PurrAnimator.StringToHash(name);
            return shortNameHash == h || fullPathHash == h;
        }

        public bool IsTag(string tag) => tagHash == PurrAnimator.StringToHash(tag);
    }

    /// <summary>Snapshot of an active transition on a <see cref="PurrAnimator"/> (<c>Animator.TransitionInfo</c>).</summary>
    public struct AnimatorTransitionInfo
    {
        public int userNameHash { get; }
        public float normalizedTime { get; }
        public bool anyState { get; }

        public bool IsUserName(string name) => userNameHash == PurrAnimator.StringToHash(name);
    }

    /// <summary>
    /// Deterministic match animator (<c>packages/animator</c>, <c>Animator.Animated</c>).
    /// Access in simulated code via a method parameter (<c>[Simulate] void Drive(PurrAnimator anim)</c>)
    /// or <c>GetComponent&lt;PurrAnimator&gt;()</c>.
    /// </summary>
    public partial class PurrAnimator : Node
    {
        /// <summary>Optional path to the <see cref="Godot.AnimationTree"/> whose <see cref="Godot.AnimationNodeStateMachine"/> is baked into this animator. Leave empty to auto-discover a child or sibling <see cref="Godot.AnimationTree"/>.</summary>
        [Export] public NodePath AnimationTree { get; set; }
        [Export] public bool applyRootMotion { get; set; }
        [Export] public float speed { get; set; } = 1f;
        /// <summary>Optional parameter names treated as one-shot triggers (parameters passed to <see cref="SetTrigger(string)"/> are also promoted automatically).</summary>
        [Export] public string[] Triggers { get; set; }
        /// <summary>Optional parameter names mapped to BlendSpace1D/BlendSpace2D blend positions (e.g. "State=param" or "State=paramX,paramY").</summary>
        [Export] public string[] BlendParameters { get; set; }
        public bool isInitialized => true;
        public int layerCount => 0;
        public int parameterCount => 0;

        public static int StringToHash(string name)
        {
            uint crc = 0xFFFFFFFFu;
            foreach (var b in Encoding.UTF8.GetBytes(name ?? ""))
            {
                crc ^= b;
                for (int k = 0; k < 8; k++)
                    crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320u : crc >> 1;
            }
            return unchecked((int)~crc);
        }

        public float GetFloat(string name) => 0f;
        public float GetFloat(int id) => 0f;
        public bool GetBool(string name) => false;
        public bool GetBool(int id) => false;
        public int GetInteger(string name) => 0;
        public int GetInteger(int id) => 0;

        public void SetFloat(string name, float value) { }
        public void SetFloat(int id, float value) { }
        public void SetFloat(string name, float value, float dampTime, float deltaTime) { }
        public void SetFloat(int id, float value, float dampTime, float deltaTime) { }
        public void SetBool(string name, bool value) { }
        public void SetBool(int id, bool value) { }
        public void SetInteger(string name, int value) { }
        public void SetInteger(int id, int value) { }
        public void SetTrigger(string name) { }
        public void SetTrigger(int id) { }
        public void ResetTrigger(string name) { }
        public void ResetTrigger(int id) { }

        public string GetLayerName(int layerIndex) => "";
        public int GetLayerIndex(string layerName) => -1;
        public float GetLayerWeight(int layerIndex) => 0f;
        public void SetLayerWeight(int layerIndex, float weight) { }

        public AnimatorStateInfo GetCurrentAnimatorStateInfo(int layerIndex = 0) => default;
        public AnimatorStateInfo GetNextAnimatorStateInfo(int layerIndex = 0) => default;
        public AnimatorTransitionInfo GetAnimatorTransitionInfo(int layerIndex = 0) => default;
        public bool IsInTransition(int layerIndex = 0) => false;
        public bool HasState(int layerIndex, int stateID) => false;

        public void Play(string stateName, int layer = -1, float normalizedTime = float.NegativeInfinity) { }
        public void Play(int stateNameHash, int layer = -1, float normalizedTime = float.NegativeInfinity) { }
        public void PlayInFixedTime(string stateName, int layer = -1, float fixedTime = float.NegativeInfinity) { }
        public void PlayInFixedTime(int stateNameHash, int layer = -1, float fixedTime = float.NegativeInfinity) { }
        public void CrossFade(string stateName, float normalizedTransitionDuration, int layer = -1, float normalizedTimeOffset = float.NegativeInfinity, float normalizedTransitionTime = 0f) { }
        public void CrossFade(int stateHashName, float normalizedTransitionDuration, int layer = -1, float normalizedTimeOffset = float.NegativeInfinity, float normalizedTransitionTime = 0f) { }
        public void CrossFadeInFixedTime(string stateName, float fixedTransitionDuration, int layer = -1, float fixedTimeOffset = 0f, float normalizedTransitionTime = 0f) { }
        public void CrossFadeInFixedTime(int stateHashName, float fixedTransitionDuration, int layer = -1, float fixedTimeOffset = 0f, float normalizedTransitionTime = 0f) { }
        public void Rebind() { }
    }
}
