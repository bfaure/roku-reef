' Clownfish: launched from the home screen (Main) or by the system as a screensaver (RunScreenSaver).
sub Main()
  RunClown()
end sub

sub RunScreenSaver()
  RunClown()
end sub

sub RunClown()
  screen = CreateObject("roSGScreen")
  port = CreateObject("roMessagePort")
  screen.setMessagePort(port)
  scene = screen.CreateScene("ClownScene")
  screen.show()
  scene.setFocus(true)
  scene.observeField("close", port)
  while true
    msg = wait(0, port)
    t = type(msg)
    if t = "roSGScreenEvent"
      if msg.isScreenClosed() then return
    else if t = "roSGNodeEvent"
      if msg.getField() = "close" and msg.getData() = true then screen.close()
    end if
  end while
end sub
