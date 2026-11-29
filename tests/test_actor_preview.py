import sys
from pathlib import Path
import unittest
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
from collect_actor_preview import skin_vertex, retarget_map, retarget_pose, included_pose

class ActorPreviewTest(unittest.TestCase):
    def test_inverse_bind_and_weighted_pose(self):
        identity=(1,0,0,0,0,1,0,0,0,0,1,0)
        translated=(1,0,0,-10,0,1,0,0,0,0,1,0)
        bones=[{"inverse_bind":identity},{"inverse_bind":translated}]
        pose=[((0,0,0),(0,0,0,1)),((10,4,0),(0,0,0,1))]
        self.assertEqual(skin_vertex((10,0,0),((0,.5),(1,.5)),bones,pose),[10,2,0])
        with self.assertRaises(ValueError):skin_vertex((0,0,0),((3,1),),bones,pose)
        with self.assertRaises(ValueError):skin_vertex((0,0,0),((0,.1),),bones,pose)

    def test_retarget_by_name_and_parent(self):
        q=(0,0,0,1)
        source=[{"name":"root","parent":-1,"pos":(0,0,0),"quat":q},
                {"name":"arm","parent":0,"pos":(10,0,0),"quat":q}]
        target=[{"name":"ROOT","parent":-1,"pos":(0,0,0),"quat":q},
                {"name":"ARM","parent":0,"pos":(12,0,0),"quat":q},
                {"name":"extra","parent":1,"pos":(1,0,0),"quat":q}]
        mapping=retarget_map(target,source)
        self.assertEqual(mapping,[0,1,-1])
        result=retarget_pose(target,source,mapping,[((2,0,0),q),((10,3,0),q)])
        self.assertEqual(result[0][0],(2,0,0))
        self.assertEqual(result[1][0],(12,3,0))
        self.assertEqual(result[2][0],(1,0,0))

    def test_included_root_preserves_authored_axes(self):
        q=(0,0,0,1)
        target=[{"name":"root","parent":-1,"pos":(0,0,38),"quat":(.70710678,0,0,.70710678)}]
        pose=[((0,0,35),q)]
        self.assertEqual(included_pose(target,[0],pose),pose)
        self.assertEqual(included_pose(target,[-1],pose),[((0,0,38),target[0]["quat"])])
